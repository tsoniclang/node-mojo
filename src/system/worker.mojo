# Linux x86-64. Validate the inherited socket before trusting worker metadata.
from std.ffi import external_call
from .descriptor import close_descriptor
from .errors import errno, failure
from ..text.cstring import copied

comptime PARENT = "TSONIC_PARENT_PID"
comptime CHANNEL = "TSONIC_PARENT_FD"


def _value(name: String) -> Int32:
    var key = name + "\0"
    var text = external_call["getenv", Int](key.as_bytes().unsafe_ptr())
    if not text:
        return -1
    var number = Int(0)
    for c in copied(text).as_bytes():
        if c < 48 or c > 57:
            return -1
        number = 10 * number + Int(c) - 48
        if number > 2147483647:
            return -1
    return Int32(number)


def _peer(fd: Int32) -> Int32:
    var values = Array[Int32, 3](fill=0)
    var length = UInt32(12)
    if external_call["getsockopt", Int32](
        fd, Int32(1), Int32(17), values.unsafe_ptr(), Pointer(to=length)
    ) != 0 or length != 12:
        return -1
    return values[0]


def _hide(name: String) raises:
    var key = name + "\0"
    if external_call["unsetenv", Int32](key.as_bytes().unsafe_ptr()) != 0:
        var code = errno()
        raise failure("unsetenv", code)


struct Identity(Movable):
    var pid: Int32
    var fd: Int32

    def __init__(out self) raises:
        self.pid = 0
        self.fd = -1
        var parent = _value(PARENT)
        var channel = _value(CHANNEL)
        if parent <= 0 or channel < 3 or _peer(channel) != parent:
            return
        if external_call["getppid", Int32]() != parent:
            # A grandchild may have inherited the same two variables.
            if external_call["kill", Int32](parent, Int32(0)) == 0 or errno() != 3:
                return
            external_call["_exit", NoneType](Int32(1))
        self.fd = channel
        self.pid = external_call["getpid", Int32]()
        if external_call["prctl", Int32, num_fixed_args=1](Int32(1), Int(9), Int(0), Int(0), Int(0)):
            var code = errno()
            raise failure("prctl", code)
        if external_call["getppid", Int32]() != parent:
            external_call["_exit", NoneType](Int32(1))
        if external_call["fcntl", Int32, num_fixed_args=2](channel, Int32(2), Int32(1)) < 0:
            var code = errno()
            raise failure("fcntl", code)
        _hide(PARENT)
        _hide(CHANNEL)

    def __deinit__(deinit self):
        if self.fd >= 0:
            close_descriptor(self.fd)
