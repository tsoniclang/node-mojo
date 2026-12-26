# Only a channel connected to the process that launched this worker establishes its identity.
from std.sys.info import CompilationTarget
from .parent_linux import Linux
from .parent_macos import MacOS
from std.ffi import external_call
from .descriptor import close_descriptor, set_cloexec
from .errors import errno, failure
from ..text.cstring import copied


trait Parent(Movable, Deinitable):
    def __init__(out self):
        ...

    def start(mut self, parent: Int32) raises:
        ...

    @staticmethod
    def peer(fd: Int32) -> Int32:
        ...


comptime _Host: Parent = Linux if CompilationTarget.is_linux() else MacOS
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


def _hide(name: String) raises:
    var key = name + "\0"
    if external_call["unsetenv", Int32](key.as_bytes().unsafe_ptr()) != 0:
        var code = errno()
        raise failure("unsetenv", code)


struct Identity(Movable):
    var pid: Int32
    var fd: Int32
    var monitor: _Host

    def __init__(out self) raises:
        self.pid = 0
        self.fd = -1
        self.monitor = _Host()
        var parent = _value(PARENT)
        var channel = _value(CHANNEL)
        if parent <= 0 or channel < 3 or _Host.peer(channel) != parent:
            return
        if external_call["getppid", Int32]() != parent:
            # A grandchild may have inherited the same two variables.
            if external_call["kill", Int32](parent, Int32(0)) == 0 or errno() != 3:
                return
            external_call["_exit", NoneType](Int32(1))
        self.fd = channel
        self.pid = external_call["getpid", Int32]()
        self.monitor.start(parent)
        if external_call["getppid", Int32]() != parent:
            external_call["_exit", NoneType](Int32(1))
        set_cloexec(channel)
        _hide(PARENT)
        _hide(CHANNEL)

    def __deinit__(deinit self):
        if self.fd >= 0:
            close_descriptor(self.fd)
