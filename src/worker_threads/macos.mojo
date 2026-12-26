from .frames import Socket
from std.ffi import external_call
from ..system.descriptor import close_descriptor, set_cloexec, set_nonblocking
from ..system.errors import errno, failure
from ..system.write import MSG_NOSIGNAL
from .descriptor import Descriptor

comptime _SOCKET = Int32(0xffff)
comptime _RIGHTS = Int32(1)
comptime _TRUNCATED = Int32(0x20)


# Darwin socklen_t and iovec counts are four bytes even on arm64.
@fieldwise_init
struct _Message[o: Origin, c: Origin](Movable):
    var name: Int
    var length: UInt32
    var vector: Pointer[Array[Int, 2], Self.o]
    var count: Int32
    var control: Pointer[Array[Int32, 5], Self.c]
    var auxiliary: UInt32
    var flags: Int32


struct MacOS(Socket):
    @staticmethod
    def pair() raises -> Array[Int32, 2]:
        var pair = Array[Int32, 2](fill=-1)
        if external_call["socketpair", Int32](Int32(1), Int32(1), Int32(0), pair.unsafe_ptr()) != 0:
            var code = errno()
            raise failure("socketpair", code)
        try:
            for fd in pair:
                set_cloexec(fd)
                set_nonblocking(fd)
        except e:
            for fd in pair:
                close_descriptor(fd)
            raise e^
        return pair^

    @staticmethod
    @always_inline
    def send(fd: Int32, vector: Array[Int, 2], attachment: Int32) -> Int:
        # Darwin rejects a non-null msg_control shorter than a header.
        if attachment < 0:
            var data = Pointer[UInt8, ImmUnsafeAnyOrigin](unsafe_from_address=vector[0])
            return external_call["send", Int](fd, data, vector[1], MSG_NOSIGNAL)
        # CMSG_LEN and CMSG_SPACE for a single right are both 16 on Darwin.
        var control: Array[Int32, 5] = [16, _SOCKET, _RIGHTS, attachment, 0]
        var msg = _Message(0, 0, Pointer(to=vector), 1, Pointer(to=control), 16, 0)
        return external_call["sendmsg", Int](fd, Pointer(to=msg), MSG_NOSIGNAL)

    @staticmethod
    @always_inline
    def read(fd: Int32, vector: Array[Int, 2], mut attachment: Descriptor) raises -> Int:
        var control = Array[Int32, 5](fill=0)
        var msg = _Message(0, 0, Pointer(to=vector), 1, Pointer(to=control), 20, 0)
        var count = external_call["recvmsg", Int](fd, Pointer(to=msg), Int32(0))
        if count >= 0:
            if msg.auxiliary >= 16 and control[1] == _SOCKET and control[2] == _RIGHTS:
                var received = Descriptor(control[3])
                if control[0] >= 20 and msg.auxiliary >= 20:
                    close_descriptor(control[4])
                if attachment.fd >= 0 or control[0] != 16:
                    raise Error("ERR_INVALID_TRANSFER_OBJECT: Expected just one port")
                set_cloexec(received.fd)
                attachment = received^
            if (msg.flags & _TRUNCATED) != 0:
                raise Error("ERR_INVALID_TRANSFER_OBJECT: Truncated control data")
        return count
