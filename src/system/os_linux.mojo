from std.ffi import external_call
from .descriptor import O_CLOEXEC, close_descriptor, read_from, read_whole
from .errno import EINTR, ENOENT
from .errors import errno, failure, path_failure


def begins(data: Span[UInt8, _], at: Int, end: Int, word: StaticString) -> Bool:
    var bytes = word.as_bytes()
    if end - at < len(bytes):
        return False
    for i in range(len(bytes)):
        if data[at + i] != bytes[i]:
            return False
    return True


def line_end(data: Span[UInt8, _], start: Int) -> Int:
    var at = start
    var size = len(data)
    while at < size and data[at] != 10:
        at += 1
    return at


def take_uint(data: Span[UInt8, _], mut pos: Int, end: Int) -> UInt64:
    while pos < end and (data[pos] < 48 or data[pos] > 57):
        pos += 1
    var value = UInt64(0)
    while pos < end and data[pos] >= 48 and data[pos] <= 57:
        value = value * 10 + UInt64(data[pos] - 48)
        pos += 1
    return value


def processors() -> UInt32:
    """The processors that this process may use."""
    var mask = Array[UInt64, 16](fill=0)
    if external_call["sched_getaffinity", Int32](Int32(0), Int(128), mask.unsafe_ptr()) == 0:
        var found = 0
        for index in range(16):
            var bits = mask[index]
            while bits != 0:
                bits &= bits - 1
                found += 1
        if found > 0:
            return UInt32(found)
    # 84 is _SC_NPROCESSORS_ONLN.
    var online = external_call["sysconf", Int](Int32(84))
    return UInt32(online) if online > 0 else UInt32(1)


comptime SystemInfo = Array[UInt64, 14]


def systemInfo() raises -> SystemInfo:
    var info = SystemInfo(fill=0)
    if external_call["sysinfo", Int32](info.unsafe_ptr()) != 0:
        var code = errno()
        raise failure("sysinfo", code)
    return info^


def memoryUnit(info: SystemInfo) -> UInt64:
    var unit = info[13] & 0xFFFFFFFF
    return unit if unit != 0 else UInt64(1)


def freeMemory() raises -> Int64:
    # Node counts reclaimable memory. MemFree alone excludes it.
    while True:
        var descriptor = external_call["open", Int32, num_fixed_args=2](
            "/proc/meminfo\0".as_bytes().unsafe_ptr(), O_CLOEXEC
        )
        if descriptor < 0:
            var code = errno()
            if code == EINTR:
                continue
            if code == ENOENT:
                break
            raise path_failure("open", "/proc/meminfo", code)
        try:
            var data = read_from(descriptor, "/proc/meminfo")
            var bytes = Span(data)
            var start = 0
            while start < len(bytes):
                var end = line_end(bytes, start)
                if begins(bytes, start, end, "MemAvailable:"):
                    return Int64(take_uint(bytes, start, end)) * 1024
                start = end + 1
            break
        finally:
            close_descriptor(descriptor)
    var info = systemInfo()
    return Int64(info[5] * memoryUnit(info))


def totalMemory() raises -> Int64:
    var info = systemInfo()
    return Int64(info[4] * memoryUnit(info))


def systemUptime() -> Float64:
    var stamp = Array[Int64, 2](fill=0)
    _ = external_call["clock_gettime", Int32](Int32(7), stamp.unsafe_ptr())
    return Float64(stamp[0]) + Float64(stamp[1]) / 1_000_000_000.0


def loadAverages() raises -> List[Float64]:
    var info = systemInfo()
    var result = List[Float64](capacity=3)
    result.append(Float64(info[1]) / 65536.0)
    result.append(Float64(info[2]) / 65536.0)
    result.append(Float64(info[3]) / 65536.0)
    return result^


def cpu_times() raises -> List[Float64]:
    var data = read_whole("/proc/stat")
    var span = Span(data)
    var hz_value = external_call["sysconf", Int](Int32(2))
    var scale = 1000.0 / (Float64(hz_value) if hz_value > 0 else 100.0)
    var result = List[Float64]()
    var pos = 0
    var size = len(data)
    while pos < size:
        var end = line_end(span, pos)
        if end - pos > 4 and begins(span, pos, end, "cpu") and span[pos + 3] >= 48 and span[pos + 3] <= 57:
            var at = pos + 3
            while at < end and span[at] >= 48 and span[at] <= 57:
                at += 1
            var user = take_uint(span, at, end)
            var nice = take_uint(span, at, end)
            var system = take_uint(span, at, end)
            var idle = take_uint(span, at, end)
            _ = take_uint(span, at, end)
            var irq = take_uint(span, at, end)
            result.append(Float64(user) * scale)
            result.append(Float64(nice) * scale)
            result.append(Float64(system) * scale)
            result.append(Float64(idle) * scale)
            result.append(Float64(irq) * scale)
        pos = end + 1
    return result^


def parse_cpuinfo(span: Span[UInt8, _], mut models: List[String], mut speeds: List[UInt32]) raises:
    var model = String("")
    var speed = UInt32(0)
    var started = False
    var pos = 0
    var size = len(span)
    while pos < size:
        var end = line_end(span, pos)
        if begins(span, pos, end, "processor"):
            if started:
                models.append(model^)
                speeds.append(speed)
            model = String("")
            speed = UInt32(0)
            started = True
        elif started and begins(span, pos, end, "model name"):
            var colon = pos
            while colon < end and span[colon] != 58:
                colon += 1
            if colon < end:
                var first = colon + 1
                while first < end and span[first] <= 32:
                    first += 1
                var last = end
                while last > first and span[last - 1] <= 32:
                    last -= 1
                model = String(from_utf8_lossy=span[first:last])
        elif started and begins(span, pos, end, "cpu MHz"):
            var colon = pos
            while colon < end and span[colon] != 58:
                colon += 1
            if colon < end:
                var at = colon + 1
                var whole = take_uint(span, at, end)
                if whole > UInt64(UInt32.max):
                    raise Error("ERR_OUT_OF_RANGE: CPU speed in MHz is above the uint32 range")
                speed = UInt32(whole)
        pos = end + 1
    if started:
        models.append(model^)
        speeds.append(speed)


def cpuSnapshot(
    mut models: List[String],
    mut speeds: List[UInt32],
    mut times: List[Float64]
) raises:
    var foundTimes = cpu_times()
    var info = read_whole("/proc/cpuinfo")
    var foundModels = List[String]()
    var foundSpeeds = List[UInt32]()
    parse_cpuinfo(Span(info), foundModels, foundSpeeds)
    var count = len(foundTimes) // 5
    if len(foundModels) > count:
        foundModels.shrink(count)
        foundSpeeds.shrink(count)
    while len(foundModels) < count:
        foundModels.append(String(""))
        foundSpeeds.append(0)
    models = foundModels^
    speeds = foundSpeeds^
    times = foundTimes^
