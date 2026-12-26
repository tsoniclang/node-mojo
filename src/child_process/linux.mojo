from std.ffi import external_call
from ..system.descriptor import O_CLOEXEC
from ..system.errors import EINTR, errno, failure


def _wait(kind: Int32, number: Int32) raises -> Int32:
    # siginfo_t is 128 bytes on Linux x86-64. si_code at 8, si_status at 24.
    var info = Array[Int32, 32](fill=0)
    while external_call["waitid", Int32](kind, number, info.unsafe_ptr(), Int32(4)) != 0:
        var code = errno()
        if code != EINTR:
            raise failure("waitid", code)
    return info[6] if info[2] == 1 else -info[6]


struct Linux:
    comptime Actions = Array[UInt64, 10]
    comptime Attributes = Array[UInt64, 42]
    comptime SignalSet = Array[UInt64, 16]

    @staticmethod
    def defaults() -> Self.SignalSet:
        var mask = Self.SignalSet(fill=0)
        _ = external_call["sigfillset", Int32](mask.unsafe_ptr())
        return mask^

    @staticmethod
    def pipe() raises -> Array[Int32, 2]:
        var pair = Array[Int32, 2](fill=-1)
        if external_call["pipe2", Int32](pair.unsafe_ptr(), O_CLOEXEC) < 0:
            var code = errno()
            raise failure("pipe2", code)
        return pair^

    @staticmethod
    def inherit(mut setup: Self.Actions, fd: Int32) -> Int32:
        return external_call["posix_spawn_file_actions_adddup2", Int32](setup.unsafe_ptr(), fd, fd)

    @staticmethod
    def standard(mut setup: Self.Actions, fd: Int32) -> Int32:
        return 0

    @staticmethod
    def flags(detached: Bool) -> Int16:
        return Int16(0x0c | (0x80 if detached else 0))

    @staticmethod
    def monitor(pid: Int32, mut status: Optional[Int32]) raises -> Int32:
        var fd = external_call["pidfd_open", Int32](pid, UInt32(0))
        if fd < 0:
            var saved = errno()
            _ = external_call["kill", Int32](pid, Int32(9))
            _ = _wait(1, pid)
            raise failure("pidfd_open", saved)
        return fd

    @staticmethod
    def wait(pid: Int32, fd: Int32) raises -> Int32:
        return _wait(3, fd)

    @staticmethod
    def send(pid: Int32, fd: Int32, signal: Int32) raises -> Bool:
        if external_call["pidfd_send_signal", Int32](fd, signal, Int(0), UInt32(0)) < 0:
            var code = errno()
            if code == 3:
                return False
            raise failure("pidfd_send_signal", code)
        return True
