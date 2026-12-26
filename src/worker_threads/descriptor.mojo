from std.ffi import external_call
from std.sys.info import CompilationTarget
from ..system.descriptor import close_descriptor, set_cloexec, F_DUPFD_CLOEXEC
from ..system.errors import EINTR, errno, failure

comptime MAX_RIGHTS = 253


@fieldwise_init
struct Descriptor(Movable):
    var fd: Int32

    def __deinit__(deinit self):
        if self.fd >= 0:
            close_descriptor(self.fd)

    def take(mut self) -> Int32:
        var result = self.fd
        self.fd = -1
        return result

    def close(mut self):
        if self.fd >= 0:
            close_descriptor(self.take())

    def duplicate(self) raises -> Self:
        while True:
            var copy = external_call["fcntl", Int32, num_fixed_args=2](self.fd, F_DUPFD_CLOEXEC, Int32(3))
            if copy >= 0:
                return Self(copy)
            var saved = errno()
            if saved != EINTR:
                raise failure("fcntl", saved)


def collect(mut rights: List[Descriptor], control: Span[Int32, _], size: Int, truncated: Bool) raises:
    # First adopt every delivered right. Any validation or fcntl failure
    # then closes the entire group, including unexamined descriptors.
    comptime linux = CompilationTarget.is_linux()
    comptime header = 4 if linux else 3
    var received = List[Descriptor]()
    var length = Int(control[0])
    var valid = size == 0
    if size >= header * 4 and control[header - 1] == 1 and control[header - 2] == Int32(1 if linux else 0xffff):
        for i in range(header, min(size, length) // 4):
            received.append(Descriptor(control[i]))
        comptime if not linux:
            if received:
                # The writer is the final physical right, outside the port count.
                var receipt = received.pop()
                receipt.close()
        valid = length <= size and length % 4 == 0 and 0 < len(received) <= MAX_RIGHTS
    if truncated or not valid or (len(rights) > 0 and len(received) > 0):
        raise Error("ERR_INVALID_TRANSFER_OBJECT: Invalid worker descriptors")
    if received:
        comptime if not linux:
            for i in range(len(received)):
                set_cloexec(received[i].fd)
        rights = received^
