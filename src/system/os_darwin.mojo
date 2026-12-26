# Darwin arm64. The Mach calls return port rights and, for CPU ticks,
# an out-of-line allocation in the calling task.
from std.ffi import external_call
from .errno import EIO
from .errors import errno, failure
from ..text.cstring import c_string


def task_port() raises -> UInt32:
    var slot = external_call["dlsym", Int](Int(-2), "mach_task_self_\0".as_bytes().unsafe_ptr())
    if not slot:
        raise failure("mach_task_self", EIO)
    return Pointer[UInt32, ImmUnsafeAnyOrigin](unsafe_from_address=slot)[]


def release_port(task: UInt32, port: UInt32):
    _ = external_call["mach_port_deallocate", Int32](task, port)


def _query(key: StaticString, address: Int, mut size: Int) -> Bool:
    return external_call["sysctlbyname", Int32](
        key.as_bytes().unsafe_ptr(), address, Pointer(to=size), Int(0), Int(0)
    ) == 0


def processors() -> UInt32:
    var count = UInt32(0)
    var size = 4
    if _query("hw.activecpu\0", Int(Pointer(to=count)), size) and count:
        return count
    return 1


def totalMemory() raises -> Int64:
    var size = 8
    var bytes = Int64(0)
    if not _query("hw.memsize\0", Int(Pointer(to=bytes)), size):
        var code = errno()
        raise failure("sysctlbyname", code)
    return bytes


def memory(available: Bool) raises -> Int64:
    var task = task_port()
    var host = external_call["mach_host_self", UInt32]()
    # HOST_VM_INFO has fifteen 32-bit words on Darwin arm64. Only the
    # process estimate also counts inactive and purgeable pages.
    var words = Array[UInt32, 15](fill=0)
    var count = UInt32(15)
    var status = external_call["host_statistics", Int32](
        host, Int32(2), words.unsafe_ptr(), Pointer(to=count)
    )
    release_port(task, host)
    if status != 0 or count < 13:
        raise failure("host_statistics", EIO)
    var pages = Int64(words[0])
    if available:
        pages += Int64(words[2]) + Int64(words[12])
    return pages * Int64(external_call["getpagesize", Int32]())


def systemUptime() -> Float64:
    # Darwin reports the boot time as a timeval. Use whole wall seconds.
    var boot = Array[Int64, 2](fill=0)
    var size = 16
    if not _query("kern.boottime\0", Int(boot.unsafe_ptr()), size) or size != 16:
        return 0.0
    return Float64(external_call["time", Int64](Int(0)) - boot[0])


def loadAverages() raises -> List[Float64]:
    var values = List[Float64]()
    values.resize(unsafe_uninit_length=3)
    if external_call["getloadavg", Int32](values.unsafe_ptr(), Int32(3)) != 3:
        raise failure("getloadavg", EIO)
    return values^


def cpuSnapshot(
    mut models: List[String],
    mut speeds: List[UInt32],
    mut times: List[Float64]
) raises:
    var brand = Array[UInt8, 256](fill=0)
    var size = 256
    var model = String()
    if _query("machdep.cpu.brand_string\0", Int(brand.unsafe_ptr()), size):
        model = c_string(Span(brand))
    var hz = UInt64(0)
    size = 8
    if not _query("hw.cpufrequency\0", Int(Pointer(to=hz)), size):
        hz = 0
    var task = task_port()
    var host = external_call["mach_host_self", UInt32]()
    var count = UInt32(0)
    var address = Int(0)
    var words = UInt32(0)
    var status = external_call["host_processor_info", Int32](
        host, Int32(2), Pointer(to=count), Pointer(to=address), Pointer(to=words)
    )
    release_port(task, host)
    if status != 0:
        raise failure("host_processor_info", EIO)
    try:
        if Int(words) != Int(count) * 4 or not address:
            raise failure("host_processor_info", EIO)
        var ticks = Pointer[UInt32, ImmUnsafeAnyOrigin](unsafe_from_address=address)
        var rate = external_call["sysconf", Int](Int32(3))  # _SC_CLK_TCK
        var scale = 1000.0 / (Float64(rate) if rate > 0 else 100.0)
        var names = List[String](capacity=Int(count))
        var mhz = List[UInt32](capacity=Int(count))
        var samples = List[Float64](capacity=Int(count) * 5)
        for i in range(Int(count)):
            names.append(model.copy())
            mhz.append(UInt32(hz // 1_000_000))
            var pos = i * 4
            samples.append(Float64(ticks[unsafe_offset=pos]) * scale)
            samples.append(Float64(ticks[unsafe_offset=pos + 3]) * scale)
            samples.append(Float64(ticks[unsafe_offset=pos + 1]) * scale)
            samples.append(Float64(ticks[unsafe_offset=pos + 2]) * scale)
            samples.append(0.0)
        models = names^
        speeds = mhz^
        times = samples^
    finally:
        _ = external_call["vm_deallocate", Int32](task, address, Int(words) * 4)
