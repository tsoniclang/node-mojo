# The functions that os.ts declares.
from std.ffi import external_call
from std.os import getuid
from std.pwd import getpwuid
from std.sys.info import CompilationTarget

from .syserror import errno, failure


def machine() -> String:
    return String("x64") if CompilationTarget.is_x86() else String("arm64")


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


def accountFolder() raises -> String:
    return getpwuid(getuid()).pw_dir


def machineName() raises -> String:
    var buffer = Array[UInt8, 256](fill=0)
    if external_call["gethostname", Int32](buffer.unsafe_ptr(), Int(255)) != 0:
        raise failure("gethostname", errno())
    var length = external_call["strlen", Int](buffer.unsafe_ptr())
    return String(from_utf8_lossy=Span(buffer)[0:length])
