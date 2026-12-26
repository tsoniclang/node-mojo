from std.ffi import external_call
from ..fs import readLink
from ..system.descriptor import read_whole
from ..system.errno import EIO
from ..system.errors import clear_errno, errno, failure, path_failure, terminated

comptime _SC_PAGESIZE = Int32(30)
comptime _MAX_UINT64 = UInt64(18446744073709551615)
comptime _MAX_INT64 = UInt64(9223372036854775807)


def _nextCount(
    data: Span[UInt8, _],
    mut pos: Int,
    end: Int,
    call: StaticString,
    path: String
) raises -> UInt64:
    while pos < end and data[pos] <= 32:
        pos += 1
    var start = pos
    var value = UInt64(0)
    while pos < end and data[pos] >= 48 and data[pos] <= 57:
        var digit = UInt64(data[pos] - 48)
        if value > (_MAX_UINT64 - digit) // 10:
            raise path_failure(call, path, EIO)
        value = value * 10 + digit
        pos += 1
    if pos == start:
        raise path_failure(call, path, EIO)
    if pos < end and data[pos] > 32:
        raise path_failure(call, path, EIO)
    return value


def _bounded(value: UInt64) raises -> Int64:
    if value > _MAX_INT64:
        raise Error("ERR_OUT_OF_RANGE: A system value does not fit in int64")
    return Int64(value)


def _statmResidentPages(data: List[UInt8]) raises -> UInt64:
    var span = Span(data)
    var pos = 0
    var end = len(span)
    _ = _nextCount(span, pos, end, "statm", "/proc/self/statm")
    var pages = _nextCount(span, pos, end, "statm", "/proc/self/statm")
    for index in range(5):
        _ = _nextCount(span, pos, end, "statm", "/proc/self/statm")
    while pos < end and span[pos] <= 32:
        pos += 1
    if pos != end:
        raise path_failure("statm", "/proc/self/statm", EIO)
    return pages


def memoryNumbers() raises -> Array[Int64, 5]:
    var statm = read_whole("/proc/self/statm")
    var pages = _statmResidentPages(statm)
    clear_errno()
    var rawPageSize = external_call["sysconf", Int](_SC_PAGESIZE)
    if rawPageSize <= 0:
        var code = errno()
        if code != 0:
            raise failure("sysconf", code)
        raise path_failure("statm", "/proc/self/statm", EIO)
    var pageSize = UInt64(rawPageSize)
    if pages > _MAX_INT64 // pageSize:
        raise Error("ERR_OUT_OF_RANGE: The resident set size is out of range")
    var rss = Int64(pages * pageSize)
    var info = Array[UInt64, 10](fill=0)
    # Linux x86-64 returns this 80-byte aggregate in a caller-supplied buffer.
    external_call["mallinfo2", NoneType](info.unsafe_ptr())
    if info[4] > _MAX_INT64 or info[0] > _MAX_UINT64 - info[4] or info[7] > _MAX_UINT64 - info[4]:
        raise Error("ERR_OUT_OF_RANGE: The heap size is out of range")
    var heapTotal = _bounded(info[0] + info[4])
    var heapUsed = _bounded(info[7] + info[4])
    var result = Array[Int64, 5](fill=0)
    result[0] = rss
    result[1] = heapTotal
    result[2] = heapUsed
    return result^


def executablePath() raises -> String:
    return readLink("/proc/self/exe")


def readMask() raises -> UInt32:
    var data = read_whole("/proc/self/status")
    var text = String(from_utf8_lossy=Span(data))
    for line in text.split("\n"):
        if line.startswith("Umask:"):
            var mask = UInt32(0)
            var letters = line.as_bytes()
            for index in range(6, len(letters)):
                var digit = letters[index]
                if digit == 9 or digit == 32:
                    continue
                if digit < 48 or digit > 55:
                    raise failure("umask", EIO)
                mask = mask * 8 + UInt32(digit - 48)
            return mask
    raise failure("umask", EIO)


def setName(text: String) raises:
    var bytes = terminated(text)
    if external_call["prctl", Int32, num_fixed_args=1](Int32(15), bytes.unsafe_ptr(), Int(0), Int(0), Int(0)):
        var code = errno()
        raise failure("prctl", code)
