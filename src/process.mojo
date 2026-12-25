# The functions that process.ts declares.
from std.ffi import external_call
from std.sys import argv, exit
from std.os import abort

from tsonic_runtime.loop import Loop

from .account import account_id, change_groups, change_id, initialize_groups, username
from .fs import readLink
from .cgroup import memory_bound
from .os import freeMemory
from .fsfile import read_whole
from .syserror import clear_errno, EINVAL
from .pipe import write_all
from .syserror import copied, errno, failure, terminated


def writeDescriptor(descriptor: Int32, text: String) raises:
    var code = write_all(descriptor, text.as_bytes())
    if code:
        raise failure("write", code)


def programArguments() -> List[String]:
    """The program twice, as the form says, and then what follows it."""
    var given = argv()
    var result = List[String](capacity=len(given) + 1)
    if len(given) > 0:
        result.append(String(given[0]))
    for argument in given:
        result.append(String(argument))
    return result^


def workingFolder() raises -> String:
    var address = external_call["getcwd", Int](Int(0), Int(0))
    if address == 0:
        var code = errno()
        raise failure("getcwd", code)
    var result = copied(address)
    external_call["free", NoneType](address)
    return result^


def variable(name: String) raises -> Optional[String]:
    var bytes = terminated(name)
    var address = external_call["getenv", Int](bytes.unsafe_ptr())
    if address == 0:
        return None
    return copied(address)


def onFirstThread() -> Bool:
    return external_call["gettid", Int32]() == external_call["getpid", Int32]()


def endProgram(code: Int32) -> Never:
    exit(code)


def processNumber() -> Int32:
    return external_call["getpid", Int32]()


def programStatus(mut loop: Loop) -> Optional[Int32]:
    return loop.status


def setProgramStatus(mut loop: Loop, code: Optional[Int32]):
    loop.status = code


comptime _EIO = Int32(5)
comptime _RUSAGE_SELF = Int32(0)
comptime _RUSAGE_THREAD = Int32(1)
comptime _CLOCK_MONOTONIC = Int32(1)
comptime _CLOCK_BOOTTIME = Int32(7)
comptime _SC_CLK_TCK = Int32(2)
comptime _SC_PAGESIZE = Int32(30)
comptime _MAX_UINT64 = UInt64(18446744073709551615)
comptime _MAX_INT64 = UInt64(9223372036854775807)


def parentNumber() -> Int32:
    return external_call["getppid", Int32]()


def userNumber(effective: Bool) -> UInt32:
    if effective:
        return external_call["geteuid", UInt32]()
    return external_call["getuid", UInt32]()


def groupNumber(effective: Bool) -> UInt32:
    if effective:
        return external_call["getegid", UInt32]()
    return external_call["getgid", UInt32]()


def groupNumbers() raises -> List[UInt32]:
    var result = List[UInt32]()
    var probe = Array[UInt32, 1](fill=0)
    while True:
        var needed = external_call["getgroups", Int32](Int32(0), probe.unsafe_ptr())
        if needed < 0:
            var code = errno()
            raise failure("getgroups", code)
        if needed == 0:
            break
        var values = List[UInt32]()
        values.resize(unsafe_uninit_length=Int(needed))
        var count = external_call["getgroups", Int32](needed, values.unsafe_ptr())
        if count < 0:
            var code = errno()
            if code == EINVAL:
                continue
            raise failure("getgroups", code)
        values.shrink(Int(count))
        result = values^
        break
    var effectiveGroup = groupNumber(True)
    var present = False
    for value in result:
        if value == effectiveGroup:
            present = True
            break
    if not present:
        result.append(effectiveGroup)
    return result^


def monotonicTime() -> Int64:
    var stamp = Array[Int64, 2](fill=0)
    _ = external_call["clock_gettime", Int32](_CLOCK_MONOTONIC, stamp.unsafe_ptr())
    return stamp[0] * 1_000_000_000 + stamp[1]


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
            raise failure(call, path, _EIO)
        value = value * 10 + digit
        pos += 1
    if pos == start:
        raise failure(call, path, _EIO)
    if pos < end and data[pos] > 32:
        raise failure(call, path, _EIO)
    return value


def _skipToken(
    data: Span[UInt8, _],
    mut pos: Int,
    end: Int,
    call: StaticString,
    path: String
) raises:
    while pos < end and data[pos] <= 32:
        pos += 1
    var start = pos
    while pos < end and data[pos] > 32:
        pos += 1
    if pos == start:
        raise failure(call, path, _EIO)


def _bounded(value: UInt64) raises -> Int64:
    if value > _MAX_INT64:
        raise Error("ERR_OUT_OF_RANGE: A system value does not fit in int64")
    return Int64(value)


def _startTicks(data: List[UInt8]) raises -> UInt64:
    var span = Span(data)
    var end = len(span)
    var close = end - 1
    while close >= 0 and span[close] != 41:
        close -= 1
    if close < 0:
        raise failure("stat", "/proc/self/stat", _EIO)
    var pos = close + 1
    for index in range(19):
        _skipToken(span, pos, end, "stat", "/proc/self/stat")
    return _nextCount(span, pos, end, "stat", "/proc/self/stat")


def processAge() raises -> Float64:
    var stamp = Array[Int64, 2](fill=0)
    if external_call["clock_gettime", Int32](_CLOCK_BOOTTIME, stamp.unsafe_ptr()) != 0:
        var code = errno()
        raise failure("clock_gettime", code)
    var boot = stamp[0] * 1_000_000_000 + stamp[1]
    var stat = read_whole("/proc/self/stat")
    var ticks = _startTicks(stat)
    clear_errno()
    var hz = external_call["sysconf", Int](_SC_CLK_TCK)
    if hz <= 0:
        var code = errno()
        if code != 0:
            raise failure("sysconf", code)
        raise failure("stat", "/proc/self/stat", _EIO)
    return Float64(boot) / 1_000_000_000.0 - Float64(ticks) / Float64(hz)


def _rusageRecord(who: Int32) raises -> Array[Int64, 18]:
    var info = Array[Int64, 18](fill=0)
    if external_call["getrusage", Int32](who, info.unsafe_ptr()) != 0:
        var code = errno()
        raise failure("getrusage", code)
    return info^


def _micros(seconds: Int64, part: Int64) raises -> Int64:
    if seconds < 0 or part < 0 or part >= 1_000_000:
        raise failure("getrusage", _EIO)
    if seconds > 9_223_372_036_854 or (seconds == 9_223_372_036_854 and part > 775_807):
        raise Error("ERR_OUT_OF_RANGE: The CPU time does not fit in int64")
    return seconds * 1_000_000 + part


def cpuNumbers(thread: Bool) raises -> Array[Int64, 2]:
    var who = _RUSAGE_THREAD if thread else _RUSAGE_SELF
    var info = _rusageRecord(who)
    var result = Array[Int64, 2](fill=0)
    result[0] = _micros(info[0], info[1])
    result[1] = _micros(info[2], info[3])
    return result^


def resourceNumbers() raises -> Array[Int64, 16]:
    var info = _rusageRecord(_RUSAGE_SELF)
    var result = Array[Int64, 16](fill=0)
    result[0] = _micros(info[0], info[1])
    result[1] = _micros(info[2], info[3])
    for index in range(2, 16):
        var value = info[index + 2]
        if value < 0:
            raise failure("getrusage", _EIO)
        result[index] = value
    return result^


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
        raise failure("statm", "/proc/self/statm", _EIO)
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
        raise failure("statm", "/proc/self/statm", _EIO)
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


def memoryLimit() raises -> Int64:
    var bound = memory_bound(False)
    return Int64(0) if bound == Int64.max else bound


def availableBytes() raises -> Int64:
    return min(memory_bound(True), freeMemory())


def executablePath() raises -> String:
    return readLink("/proc/self/exe")


def changeDirectory(path: String) raises:
    var bytes = terminated(path)
    if external_call["chdir", Int32](bytes.unsafe_ptr()) != 0:
        var code = errno()
        raise failure("chdir", path, code)


def environmentNames() raises -> List[String]:
    var symbol = external_call["dlsym", Int](Int(0), "environ\0".as_bytes().unsafe_ptr())
    if not symbol:
        raise failure("environ", _EIO)
    var address = Pointer[Int, ImmUnsafeAnyOrigin](unsafe_from_address=symbol)[]
    var result = List[String]()
    if address:
        var entries = Pointer[Int, ImmUnsafeAnyOrigin](unsafe_from_address=address)
        var index = 0
        while entries[unsafe_offset=index] != 0:
            var key = Pointer[UInt8, ImmUnsafeAnyOrigin](unsafe_from_address=entries[unsafe_offset=index])
            var size = external_call["strcspn", Int](key, "=\0".as_bytes().unsafe_ptr())
            if size > 0 and key[unsafe_offset=size] == 61:
                result.append(String(from_utf8_lossy=Span[UInt8, ImmUnsafeAnyOrigin](unsafe_ptr=key, length=size)))
            index += 1
    return result^


def setVariable(name: String, value: String) raises:
    var key = terminated(name)
    var data = terminated(value)
    if external_call["setenv", Int32](key.unsafe_ptr(), data.unsafe_ptr(), Int32(1)) != 0:
        var code = errno()
        raise failure("setenv", code)


def unsetVariable(name: String) raises:
    var key = terminated(name)
    if external_call["unsetenv", Int32](key.unsafe_ptr()) != 0:
        var code = errno()
        raise failure("unsetenv", code)


struct Title(Defaultable, Movable):
    var value: String

    def __init__(out self):
        var arguments = argv()
        self.value = String(arguments[0]) if arguments else String()


def currentTitle(mut title: Title) -> String:
    return title.value


def updateTitle(mut title: Title, text: String) raises:
    var bytes = terminated(text)
    if external_call["prctl", Int32, num_fixed_args=1](Int32(15), bytes.unsafe_ptr(), Int(0), Int(0), Int(0)):
        var code = errno()
        raise failure("prctl", code)
    title.value = text


def abortProgram() -> Never:
    abort()


def signalProcess(pid: Int32, number: Int32) raises -> Bool:
    if external_call["kill", Int32](pid, number) != 0:
        var code = errno()
        raise failure("kill", code)
    return True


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
                    raise failure("umask", _EIO)
                mask = mask * 8 + UInt32(digit - 48)
            return mask
    raise failure("umask", _EIO)


def writeMask(mask: UInt32) -> UInt32:
    return external_call["umask", UInt32](mask)


def accountNumber(name: String, user: Bool) raises -> UInt32:
    return account_id(name, user)


def accountName(number: UInt32) raises -> String:
    return username(number)


def setNumber(user: Bool, effective: Bool, number: UInt32) raises:
    change_id(user, effective, number)


def setSupplementary(groups: List[UInt32]) raises:
    change_groups(groups)


def initializeGroups(user: String, group: UInt32) raises:
    initialize_groups(user, group)
