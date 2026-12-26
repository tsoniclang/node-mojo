from .frames import Socket
from std.ffi import external_call
from ..system.descriptor import close_descriptor, O_CLOEXEC, O_NONBLOCK
from ..system.errors import errno, failure
from ..system.write import MSG_NOSIGNAL
from .descriptor import Descriptor

comptime _CMSG_CLOEXEC = Int32(0x40000000)


@fieldwise_init
struct _Message[o: Origin, c: Origin](Movable):
    var name: Int
    var length: Int
    var vector: Pointer[Array[Int, 2], Self.o]
    var count: Int
    var control: Pointer[Array[Int32, 6], Self.c]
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
    def send(fd: Int32, vector: Array[Int, 2], attachment: Int32) -> Int:
        var control: Array[Int32, 6] = [20, 0, 1, 1, attachment, 0]
        var length = 24 if attachment >= 0 else 0
        var msg = _Message(0, 0, Pointer(to=vector), 1, Pointer(to=control), length, 0)
        return external_call["sendmsg", Int](fd, Pointer(to=msg), MSG_NOSIGNAL)

    @staticmethod
    @always_inline
    def read(fd: Int32, vector: Array[Int, 2], mut attachment: Descriptor) raises -> Int:
        var control = Array[Int32, 6](fill=0)
        var msg = _Message(0, 0, Pointer(to=vector), 1, Pointer(to=control), 24, 0)
        var count = external_call["recvmsg", Int](fd, Pointer(to=msg), _CMSG_CLOEXEC)
        if count >= 0:
            if msg.auxiliary >= 20 and control[2] == 1 and control[3] == 1:
                var received = Descriptor(control[4])
                if control[0] >= 24:
                    close_descriptor(control[5])
                if attachment.fd >= 0 or control[0] != 20:
                    raise Error("ERR_INVALID_TRANSFER_OBJECT: Expected just one port")
                attachment = received^
            if (msg.flags & 8) != 0:
                raise Error("ERR_INVALID_TRANSFER_OBJECT: Truncated control data")
        return count
