# Clock readings for the timeline, console and process.
from std.ffi import external_call
from std.sys.info import CompilationTarget
from .errno import EIO, clear_errno, errno, failure

comptime MONOTONIC = Int32(1 if CompilationTarget.is_linux() else 6)


def _nanoseconds(clock: Int32) -> Int64:
    var stamp = Array[Int64, 2](fill=0)
    _ = external_call["clock_gettime", Int32](clock, stamp.unsafe_ptr())
    return stamp[0] * 1_000_000_000 + stamp[1]


def monotonic_ns() -> Int64:
    return _nanoseconds(MONOTONIC)


def realtime_ns() -> Int64:
    return _nanoseconds(0)


def _linux_age() raises -> Float64:
    with open("/proc/self/stat", "r") as file:
        var text = file.read()
    # The parenthesized comm field can itself contain closing parentheses.
    var close = text.rfind(")")
    if not close or close.value() + 2 >= text.byte_length():
        raise failure("stat /proc/self/stat", EIO)
    var fields = String(text[byte = close.value() + 2 :]).split(" ")
    if len(fields) <= 19:
        raise failure("stat /proc/self/stat", EIO)
    var ticks = Float64(Int(String(fields[19])))
    clear_errno()
    var frequency = external_call["sysconf", Int](Int32(2))  # _SC_CLK_TCK
    if frequency <= 0:
        var code = errno()
        raise failure("sysconf", code if code else EIO)
    return Float64(_nanoseconds(7)) / 1_000_000_000.0 - ticks / Float64(frequency)


def _mac_age() raises -> Float64:
    # PROC_PIDTBSDINFO. The last two fields of proc_bsdinfo are start seconds and microseconds.
    var record = Array[UInt64, 17](fill=0)
    var pid = external_call["getpid", Int32]()
    var size = external_call["proc_pidinfo", Int32](
        pid, Int32(3), UInt64(0), record.unsafe_ptr(), Int32(136)
    )
    if size != 136:
        var code = errno()
        raise failure("proc_pidinfo", code if size <= 0 and code != 0 else EIO)
    var start = Int64(record[15]) * 1_000_000_000 + Int64(record[16]) * 1000
    return Float64(max(Int64(0), realtime_ns() - start)) / 1_000_000_000.0


def process_age() raises -> Float64:
    """Elapsed seconds since process start, including time asleep."""
    comptime if CompilationTarget.is_linux():
        return _linux_age()
    else:
        return _mac_age()
