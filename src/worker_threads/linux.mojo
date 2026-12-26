from tsonic_runtime.loop import Loop
from .frames import Socket
from std.ffi import external_call
from ..system.descriptor import O_CLOEXEC, O_NONBLOCK
from ..system.errors import errno, failure
from ..system.write import MSG_NOSIGNAL
from ..system.errors import errno
from .descriptor import Descriptor, collect

comptime _CMSG_CLOEXEC = Int32(0x40000000)


@fieldwise_init
struct _Message[o: Origin, c: Origin](Movable):
    var name: Int
    var length: Int
    var vector: Pointer[Array[Int, 2], Self.o]
    var count: Int
    var control: Pointer[Array[Int32, 258], Self.c]
    var auxiliary: Int
    var flags: Int


struct Linux(Socket):
    @staticmethod
    def pair() raises -> Array[Int32, 2]:
        var pair = Array[Int32, 2](fill=-1)
        var flags = Int32(1) | O_NONBLOCK | O_CLOEXEC
        if external_call["socketpair", Int32](Int32(1), flags, Int32(0), pair.unsafe_ptr()) != 0:
            var saved = errno()
            raise failure("socketpair", saved)
        return pair^

    @staticmethod
    @always_inline
    def send(mut loop: Loop, fd: Int32, vector: Array[Int, 2], mut rights: List[Descriptor]) raises -> Int:
        var control = Array[Int32, 258](fill=0)
        var length = 0
        if rights:
            control[0] = Int32(16 + 4 * len(rights))
            control[2] = 1
            control[3] = 1
            for i in range(len(rights)):
                control[4 + i] = rights[i].fd
            length = (Int(control[0]) + 7) & ~7
        var msg = _Message(0, 0, Pointer(to=vector), 1, Pointer(to=control), length, 0)
        var count = external_call["sendmsg", Int](fd, Pointer(to=msg), MSG_NOSIGNAL)
        return count if count >= 0 else -Int(errno())

    @staticmethod
    @always_inline
    def read(fd: Int32, vector: Array[Int, 2], mut rights: List[Descriptor]) raises -> Int:
        var control = Array[Int32, 258](fill=0)
        var msg = _Message(0, 0, Pointer(to=vector), 1, Pointer(to=control), 1032, 0)
        var count = external_call["recvmsg", Int](fd, Pointer(to=msg), _CMSG_CLOEXEC)
        if count >= 0:
            collect(rights, Span(control), msg.auxiliary, (msg.flags & 8) != 0)
        return count
