# Clock readings for the timeline, console and process.
from std.ffi import external_call
from std.sys.info import CompilationTarget
from .linux import start_since_boot
from .macos import start_epoch_ns

comptime MONOTONIC = Int32(1 if CompilationTarget.is_linux() else 6)


def _nanoseconds(clock: Int32) -> Int64:
    var stamp = Array[Int64, 2](fill=0)
    _ = external_call["clock_gettime", Int32](clock, stamp.unsafe_ptr())
    return stamp[0] * 1_000_000_000 + stamp[1]


def monotonic_ns() -> Int64:
    return _nanoseconds(MONOTONIC)


def realtime_ns() -> Int64:
    return _nanoseconds(0)


def process_age() raises -> Float64:
    """Elapsed seconds since process start, including time asleep."""
    comptime if CompilationTarget.is_linux():
        var start = start_since_boot()
        return Float64(_nanoseconds(7)) / 1_000_000_000.0 - start  # CLOCK_BOOTTIME
    else:
        var start = start_epoch_ns()
        return Float64(max(Int64(0), realtime_ns() - start)) / 1_000_000_000.0
