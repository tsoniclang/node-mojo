from std.ffi import external_call
from ..system.errno import EIO
from ..system.errors import errno, failure, terminated
from ..system.os_darwin import release_port, task_port
from ..text.cstring import c_string


def _usage() raises -> Array[UInt64, 12]:
    # RUSAGE_INFO_V0. The UUID occupies the first two words.
    var usage = Array[UInt64, 12](fill=0)
    var pid = external_call["getpid", Int32]()
    if external_call["proc_pid_rusage", Int32](pid, Int32(0), usage.unsafe_ptr()) != 0:
        var code = errno()
        raise failure("proc_pid_rusage", code)
    return usage^


def threadTimes() raises -> Array[Int64, 2]:
    var task = task_port()
    var thread = external_call["mach_thread_self", UInt32]()
    var data = Array[Int32, 10](fill=0)
    var count = UInt32(10)
    var status = external_call["thread_info", Int32](thread, Int32(3), data.unsafe_ptr(), Pointer(to=count))
    release_port(task, thread)
    if status != 0 or count < 4:
        raise failure("thread_info", EIO)
    var times = Array[Int64, 2](fill=0)
    for i in range(2):
        var seconds = data[2 * i]
        var micros = data[2 * i + 1]
        if seconds < 0 or micros < 0 or micros >= 1_000_000:
            raise failure("thread_info", EIO)
        times[i] = Int64(seconds) * 1_000_000 + Int64(micros)
    return times^


def memoryNumbers() raises -> Array[Int64, 5]:
    var usage = _usage()
    var stats = Array[UInt64, 4](fill=0)
    # A null zone asks for totals across all malloc zones.
    external_call["malloc_zone_statistics", NoneType](Int(0), stats.unsafe_ptr())
    var result = Array[Int64, 5](fill=0)
    if max(usage[8], max(stats[1], stats[3])) > UInt64(Int64.max):
        raise Error("ERR_OUT_OF_RANGE: The memory size is out of range")
    result[0] = Int64(usage[8])
    result[1] = Int64(stats[3])
    result[2] = Int64(stats[1])
    return result^


def executablePath() raises -> String:
    var buffer = Array[UInt8, 4096](fill=0)
    var pid = external_call["getpid", Int32]()
    if external_call["proc_pidpath", Int32](pid, buffer.unsafe_ptr(), UInt32(4096)) <= 0:
        var code = errno()
        raise failure("proc_pidpath", code)
    return c_string(Span(buffer))


def setName(text: String) raises:
    var bytes = terminated(text)
    if len(bytes) > 64:
        var end = 63
        while end > 0 and (bytes[end] & 0xc0) == 0x80:
            end -= 1
        bytes[end] = 0
    var code = external_call["pthread_setname_np", Int32](bytes.unsafe_ptr())
    if code:
        raise failure("pthread_setname_np", code)


def setMask(mut word: UInt32, mask: UInt32, restore: Bool) -> UInt32:
    external_call["os_unfair_lock_lock", NoneType](Pointer(to=word))
    var old = external_call["umask", UInt16](UInt16(mask & 0xffff))
    if restore:
        _ = external_call["umask", UInt16](old)
    external_call["os_unfair_lock_unlock", NoneType](Pointer(to=word))
    return UInt32(old)
