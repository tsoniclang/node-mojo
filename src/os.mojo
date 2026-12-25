# The functions that os.ts declares.
from std.ffi import external_call
from std.os import getuid
from std.pwd import getpwuid
from std.sys.info import CompilationTarget

from .fsfile import O_CLOEXEC, close_descriptor, read_from, read_whole
from .syserror import EINTR, ENOENT, clear_errno, copied, errno, failure

comptime AF_INET = UInt16(2)
comptime AF_INET6 = UInt16(10)
comptime AF_PACKET = UInt16(17)
comptime IFF_LOOPBACK = UInt32(8)


@fieldwise_init
struct AddressSlot(TrivialRegisterPassable):
    var value: Int


def c_string(buffer: Span[UInt8, _]) -> String:
    var end = 0
    while end < len(buffer) and buffer[end] != 0:
        end += 1
    return String(from_utf8_lossy=buffer[0:end])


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


def take_float(data: Span[UInt8, _], mut pos: Int, end: Int) -> Float64:
    while pos < end and (data[pos] < 48 or data[pos] > 57):
        pos += 1
    var value = 0.0
    while pos < end and data[pos] >= 48 and data[pos] <= 57:
        value = value * 10.0 + Float64(data[pos] - 48)
        pos += 1
    if pos < end and data[pos] == 46:
        pos += 1
        var scale = 0.1
        while pos < end and data[pos] >= 48 and data[pos] <= 57:
            value += Float64(data[pos] - 48) * scale
            scale *= 0.1
            pos += 1
    return value


def byte_at(address: Int) -> UInt8: return Pointer[UInt8, ImmUnsafeAnyOrigin](unsafe_from_address=address)[]


def word_at(address: Int, offset: Int) -> Int: return Pointer[Int, ImmUnsafeAnyOrigin](unsafe_from_address=address + offset)[]


def dword_at(address: Int, offset: Int) -> UInt32: return Pointer[UInt32, ImmUnsafeAnyOrigin](unsafe_from_address=address + offset)[]


def same_c_text(left: Int, right: Int) -> Bool:
    var a = Pointer[UInt8, ImmUnsafeAnyOrigin](unsafe_from_address=left)
    var b = Pointer[UInt8, ImmUnsafeAnyOrigin](unsafe_from_address=right)
    return external_call["strcmp", Int32](a, b) == 0


def mac_text(block: Int) -> String:
    var length = Int(byte_at(block + 11))
    if length > 8:
        length = 8
    if length == 0:
        return String("00:00:00:00:00:00")
    var text = String(unsafe_uninit_length=length * 3 - 1)
    var out = text.unsafe_ptr_mut()
    var digits = "0123456789abcdef".as_bytes()
    for i in range(length):
        var value = Int(byte_at(block + 12 + i))
        if i > 0:
            out.unsafe_offset(3 * i - 1)[] = UInt8(58)
        out.unsafe_offset(3 * i)[] = digits[value >> 4]
        out.unsafe_offset(3 * i + 1)[] = digits[value & 15]
    return text^


def address_text(block: Int, family: UInt16) raises -> String:
    var text = Array[UInt8, 46](fill=0)
    var zero = Array[UInt8, 16](fill=0)
    var af = Int32(2) if family == AF_INET else Int32(10)
    var output: Int
    if block != 0:
        var offset = Int(4) if family == AF_INET else Int(8)
        var source = Pointer[UInt8, ImmUnsafeAnyOrigin](unsafe_from_address=block + offset)
        output = external_call["inet_ntop", Int](af, source, text.unsafe_ptr(), UInt32(46))
    else:
        output = external_call["inet_ntop", Int](af, zero.unsafe_ptr(), text.unsafe_ptr(), UInt32(46))
    if output == 0:
        var code = errno()
        raise failure("inet_ntop", code)
    return c_string(Span(text))


def targetArchitecture() -> String: return String("x64") if CompilationTarget.is_x86() else String("arm64")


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


def accountFolder() raises -> String: return getpwuid(getuid()).pw_dir


def machineName() raises -> String:
    var buffer = Array[UInt8, 256](fill=0)
    if external_call["gethostname", Int32](buffer.unsafe_ptr(), Int(255)) != 0:
        var code = errno()
        raise failure("gethostname", code)
    return c_string(Span(buffer))


def unameField(which: Int32) raises -> String:
    var buffer = Array[UInt8, 390](fill=0)
    if external_call["uname", Int32](buffer.unsafe_ptr()) != 0:
        var code = errno()
        raise failure("uname", code)
    var start = Int(which) * 65
    return c_string(Span(buffer)[start : start + 65])


def kernelMachine() raises -> String: return unameField(4)


def releaseName() raises -> String: return unameField(2)


def versionName() raises -> String: return unameField(3)


def systemName() raises -> String: return unameField(0)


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
            raise failure("open", "/proc/meminfo", code)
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


def parse_cpuinfo(span: Span[UInt8, _], mut models: List[String], mut speeds: List[Float64]):
    var model = String("")
    var speed = 0.0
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
            speed = 0.0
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
                speed = take_float(span, at, end)
        pos = end + 1
    if started:
        models.append(model^)
        speeds.append(speed)


def cpuSnapshot(
    mut models: List[String],
    mut speeds: List[Float64],
    mut times: List[Float64]
) raises:
    var foundTimes = cpu_times()
    var info = read_whole("/proc/cpuinfo")
    var foundModels = List[String]()
    var foundSpeeds = List[Float64]()
    parse_cpuinfo(Span(info), foundModels, foundSpeeds)
    var count = len(foundTimes) // 5
    if len(foundModels) > count:
        foundModels.shrink(count)
        foundSpeeds.shrink(count)
    while len(foundModels) < count:
        foundModels.append(String(""))
        foundSpeeds.append(0.0)
    models = foundModels^
    speeds = foundSpeeds^
    times = foundTimes^


def networkSnapshot(
    mut interfaceNames: List[String],
    mut owners: List[UInt32],
    mut addresses: List[String],
    mut netmasks: List[String],
    mut families: List[Int32],
    mut macs: List[String],
    mut internals: List[Bool],
    mut scopeIds: List[Int64]
) raises:
    var slot = AddressSlot(0)
    if external_call["getifaddrs", Int32](Pointer(to=slot)) != 0:
        var code = errno()
        raise failure("getifaddrs", code)
    var head = slot.value
    var names = List[String]()
    var namePointers = List[Int]()
    var ownerValues = List[UInt32]()
    var addressValues = List[String]()
    var netmaskValues = List[String]()
    var familyValues = List[Int32]()
    var macValues = List[String]()
    var internalValues = List[Bool]()
    var scopeValues = List[Int64]()
    var macNamePointers = List[Int]()
    var macTexts = List[String]()
    try:
        var node = head
        while node != 0:
            var block = word_at(node, 24)
            if block != 0:
                var family = Pointer[UInt16, ImmUnsafeAnyOrigin](unsafe_from_address=block)[]
                if family == AF_PACKET:
                    var nameAddress = word_at(node, 8)
                    var known = False
                    for j in range(len(macNamePointers)):
                        if same_c_text(nameAddress, macNamePointers[j]):
                            known = True
                            break
                    if not known:
                        macNamePointers.append(nameAddress)
                        macTexts.append(mac_text(block))
            node = word_at(node, 0)
        node = head
        while node != 0:
            var block = word_at(node, 24)
            if block != 0:
                var family = Pointer[UInt16, ImmUnsafeAnyOrigin](unsafe_from_address=block)[]
                if family == AF_INET or family == AF_INET6:
                    var nameAddress = word_at(node, 8)
                    var index = -1
                    for j in range(len(namePointers)):
                        if same_c_text(nameAddress, namePointers[j]):
                            index = j
                            break
                    if index < 0:
                        index = len(names)
                        names.append(copied(nameAddress))
                        namePointers.append(nameAddress)
                    ownerValues.append(UInt32(index))
                    addressValues.append(address_text(block, family))
                    netmaskValues.append(address_text(word_at(node, 32), family))
                    familyValues.append(Int32(4) if family == AF_INET else Int32(6))
                    var macIndex = -1
                    for j in range(len(macNamePointers)):
                        if same_c_text(nameAddress, macNamePointers[j]):
                            macIndex = j
                            break
                    if macIndex >= 0:
                        macValues.append(String(macTexts[macIndex]))
                    else:
                        macValues.append(String("00:00:00:00:00:00"))
                    internalValues.append((dword_at(node, 16) & IFF_LOOPBACK) != 0)
                    if family == AF_INET6:
                        scopeValues.append(Int64(dword_at(block, 24)))
                    else:
                        scopeValues.append(Int64(-1))
            node = word_at(node, 0)
    finally:
        if head != 0:
            external_call["freeifaddrs", NoneType](Pointer[UInt8, ImmUnsafeAnyOrigin](unsafe_from_address=head))
    interfaceNames = names^
    owners = ownerValues^
    addresses = addressValues^
    netmasks = netmaskValues^
    families = familyValues^
    macs = macValues^
    internals = internalValues^
    scopeIds = scopeValues^


def processId(pid: Int32) -> UInt32: return UInt32(Int64(pid) & 0xFFFFFFFF)


def processPriority(pid: Int32) raises -> Int32:
    clear_errno()
    var value = external_call["getpriority", Int32](Int32(0), processId(pid))
    if value == -1:
        var code = errno()
        if code != 0:
            raise failure("getpriority", code)
    return value


def setProcessPriority(pid: Int32, priority: Int32) raises:
    if external_call["setpriority", Int32](Int32(0), processId(pid), priority) != 0:
        var code = errno()
        raise failure("setpriority", code)


def accountDetails(
    mut username: String,
    mut uid: Int64,
    mut gid: Int64,
    mut shell: String,
    mut homedir: String
) raises:
    var entry = getpwuid(getuid())
    uid = Int64(entry.pw_uid)
    gid = Int64(entry.pw_gid)
    swap(username, entry.pw_name)
    swap(shell, entry.pw_shell)
    swap(homedir, entry.pw_dir)
