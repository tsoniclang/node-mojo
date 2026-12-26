from std.ffi import external_call
from tsonic_runtime.kqueue import Event, add, change, once, queue
from ..system.descriptor import close_descriptor, set_cloexec
from ..system.errors import EINTR, errno, failure

comptime _PROC = Int16(-5)
comptime _EXIT = UInt32(0x80000000)


def _reap(pid: Int32) raises -> Int32:
    var status = Int32(0)
    while external_call["waitpid", Int32](pid, Pointer(to=status), Int32(0)) < 0:
        var code = errno()
        if code != EINTR:
            raise failure("waitpid", code)
    var signal = status & 127
    if signal:
        return -signal
    return (status >> 8) & 255


struct MacOS:
    # Both POSIX spawn objects hold an opaque pointer. sigset_t is one word.
    comptime Actions = Array[UInt64, 1]
    comptime Attributes = Array[UInt64, 1]
    comptime SignalSet = Array[UInt32, 1]

    @staticmethod
    def defaults() -> Self.SignalSet:
        return Self.SignalSet(fill=UInt32(0xffffffff))

    @staticmethod
    def pipe() raises -> Array[Int32, 2]:
        var pair = Array[Int32, 2](fill=-1)
        if external_call["pipe", Int32](pair.unsafe_ptr()) < 0:
            var code = errno()
            raise failure("pipe", code)
        try:
            for fd in pair:
                set_cloexec(fd)
        except e:
            for fd in pair:
                close_descriptor(fd)
            raise e^
        return pair^

    @staticmethod
    def inherit(mut setup: Self.Actions, fd: Int32) -> Int32:
        return external_call["posix_spawn_file_actions_addinherit_np", Int32](setup.unsafe_ptr(), fd)

    @staticmethod
    def standard(mut setup: Self.Actions, fd: Int32) -> Int32:
        # Leave a standard descriptor closed if the parent did so.
        if external_call["fcntl", Int32, num_fixed_args=2](fd, Int32(1)) < 0:
            var code = errno()
            return 0 if code == 9 else code
        return Self.inherit(setup, fd)

    @staticmethod
    def flags(detached: Bool) -> Int16:
        # CLOEXEC_DEFAULT prevents an unrelated descriptor from escaping during setup.
        return Int16(0x400c | (0x400 if detached else 0))

    @staticmethod
    def monitor(pid: Int32, mut status: Optional[Int32]) raises -> Int32:
        var fd = queue()
        var code = errno() if fd < 0 else change(fd, Event(Int(pid), _PROC, add | once, _EXIT))
        if code == 0:
            return fd
        if fd >= 0:
            close_descriptor(fd)
            if code == 3:  # ESRCH: already exited before registration.
                status = _reap(pid)
                return -1
        _ = external_call["kill", Int32](pid, Int32(9))
        _ = _reap(pid)
        raise failure("kevent", code)

    @staticmethod
    def wait(pid: Int32, fd: Int32) raises -> Int32:
        return _reap(pid)

    @staticmethod
    def send(pid: Int32, fd: Int32, signal: Int32) raises -> Bool:
        if external_call["kill", Int32](pid, signal) < 0:
            var code = errno()
            if code == 3:
                return False
            raise failure("kill", code)
        return True
