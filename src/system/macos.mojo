# Darwin process start in Unix nanoseconds and SIGPIPE-safe output.
from std.ffi import external_call
from .errno import EIO, errno, failure


def start_epoch_ns() raises -> Int64:
    # PROC_PIDTBSDINFO. The last two fields of proc_bsdinfo are start seconds and microseconds.
    var record = Array[UInt64, 17](fill=0)
    var pid = external_call["getpid", Int32]()
    var size = external_call["proc_pidinfo", Int32](
        pid, Int32(3), UInt64(0), record.unsafe_ptr(), Int32(136)
    )
    if size != 136:
        var code = errno()
        raise failure("proc_pidinfo", code if size <= 0 and code != 0 else EIO)
    return Int64(record[15]) * 1_000_000_000 + Int64(record[16]) * 1000


def write_once(descriptor: Int32, vectors: Span[Int, _], count: Int32) -> Int:
    # F_SETNOSIGPIPE applies to the open file description. Never toggle it off between writers.
    if external_call["fcntl", Int32, num_fixed_args=2](descriptor, Int32(73), Int32(1)) < 0:
        return -Int(errno())
    var sent = external_call["writev", Int](descriptor, vectors.unsafe_ptr(), count)
    return sent if sent >= 0 else -Int(errno())
