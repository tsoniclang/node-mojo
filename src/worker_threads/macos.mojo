from tsonic_runtime.loop import Handler, Loop
from tsonic_runtime.fault import Failure
from std.memory import ArcPointer
from ..child_process.macos import MacOS as ChildPlatform
from .frames import Socket
from std.ffi import external_call
from ..system.descriptor import close_descriptor, set_cloexec, set_nonblocking
from ..system.errors import errno, failure
from ..system.write import MSG_NOSIGNAL
from .descriptor import Descriptor, collect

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
    var control: Pointer[Array[Int32, 257], Self.c]
    var auxiliary: UInt32
    var flags: Int32


@fieldwise_init
struct _Receipt(Handler, not Deinitable):
    var reader: Descriptor
    var ports: ArcPointer[List[Descriptor]]

    def call(mut self, mut loop: Loop) raises Failure -> Optional[UInt64]:
        return None

    def end(deinit self, mut loop: Loop) raises Failure:
        pass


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
    def send(mut loop: Loop, fd: Int32, vector: Array[Int, 2], mut rights: List[Descriptor]) raises -> Int:
        if not rights:
            var data = Pointer[UInt8, ImmUnsafeAnyOrigin](unsafe_from_address=vector[0])
            var sent = external_call["send", Int](fd, data, vector[1], MSG_NOSIGNAL)
            return sent if sent >= 0 else -Int(errno())
        # XNU can flush a socket whose only references are in transit.
        # Register before sending so failure never strands a delivered port.
        var pair = ChildPlatform.pipe()
        var writer = Descriptor(pair[1])
        var held = ArcPointer(List[Descriptor]())
        loop.when_readable(pair[0], _Receipt(Descriptor(pair[0]), held))
        var control = Array[Int32, 257](fill=0)
        control[0] = Int32(12 + 4 * (len(rights) + 1))
        control[1] = _SOCKET
        control[2] = _RIGHTS
        for i in range(len(rights)):
            control[3 + i] = rights[i].fd
        control[3 + len(rights)] = writer.fd
        var msg = _Message(0, 0, Pointer(to=vector), 1, Pointer(to=control), UInt32(control[0]), 0)
        var count = external_call["sendmsg", Int](fd, Pointer(to=msg), MSG_NOSIGNAL)
        var result = count if count >= 0 else -Int(errno())
        writer.close()
        if count > 0:
            swap(held[], rights)
        return result

    @staticmethod
    @always_inline
    def read(fd: Int32, vector: Array[Int, 2], mut rights: List[Descriptor]) raises -> Int:
        var control = Array[Int32, 257](fill=0)
        var msg = _Message(0, 0, Pointer(to=vector), 1, Pointer(to=control), 1028, 0)
        var count = external_call["recvmsg", Int](fd, Pointer(to=msg), Int32(0))
        if count >= 0:
            collect(rights, Span(control), Int(msg.auxiliary), (msg.flags & _TRUNCATED) != 0)
        return count
