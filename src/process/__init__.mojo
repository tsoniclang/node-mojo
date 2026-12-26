# The functions that process.ts declares.
from std.ffi import external_call
from std.sys import argv
from std.sys.info import CompilationTarget

from tsonic_runtime.loop import Loop

from .account import account_id, change_groups, change_id, initialize_groups, username
from . import linux, darwin
from .cgroup import memory_bound
from ..system import os_linux, os_darwin
from ..system.clock import monotonic_ns, process_age
from ..system.context import environment_address
from ..system.errno import EIO, EINVAL
from ..system.errors import errno, failure, path_failure, terminated

comptime _LINUX = CompilationTarget.is_linux()


def programArguments() -> List[String]:
    """The program twice, as the form says, and then what follows it."""
    var given = argv()
    var result = List[String](capacity=len(given) + 1)
    if len(given) > 0:
        result.append(String(given[0]))
    for argument in given:
        result.append(String(argument))
    return result^


def onFirstThread() -> Bool:
    comptime if _LINUX:
        return external_call["gettid", Int32]() == external_call["getpid", Int32]()
    else:
        return external_call["pthread_main_np", Int32]() != 0


def processNumber() -> Int32:
    return external_call["getpid", Int32]()


def programStatus(mut loop: Loop) -> Optional[Int32]:
    return loop.status


def setProgramStatus(mut loop: Loop, code: Optional[Int32]):
    loop.status = code


comptime _RUSAGE_SELF = Int32(0)
comptime _RUSAGE_THREAD = Int32(1)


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
    return monotonic_ns()


def _rusageRecord(who: Int32) raises -> Array[Int64, 18]:
    var info = Array[Int64, 18](fill=0)
    if external_call["getrusage", Int32](who, info.unsafe_ptr()) != 0:
        var code = errno()
        raise failure("getrusage", code)
    comptime if not _LINUX:
        # timeval.tv_usec is 32 bits with four padding bytes on Darwin.
        info[1] &= 0xffffffff
        info[3] &= 0xffffffff
        info[4] //= 1024
    return info^


def _micros(seconds: Int64, part: Int64) raises -> Int64:
    if seconds < 0 or part < 0 or part >= 1_000_000:
        raise failure("getrusage", EIO)
    if seconds > 9_223_372_036_854 or (seconds == 9_223_372_036_854 and part > 775_807):
        raise Error("ERR_OUT_OF_RANGE: The CPU time does not fit in int64")
    return seconds * 1_000_000 + part


def cpuNumbers(thread: Bool) raises -> Array[Int64, 2]:
    comptime if not _LINUX:
        if thread:
            return darwin.threadTimes()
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
            raise failure("getrusage", EIO)
        result[index] = value
    return result^


def memoryLimit() raises -> Int64:
    var bound = memory_bound(False)
    return Int64(0) if bound == Int64.max else bound


def availableBytes() raises -> Int64:
    comptime if _LINUX:
        return min(memory_bound(True), os_linux.freeMemory())
    else:
        return os_darwin.memory(True)


def changeDirectory(path: String) raises:
    var bytes = terminated(path)
    if external_call["chdir", Int32](bytes.unsafe_ptr()) != 0:
        var code = errno()
        raise path_failure("chdir", path, code)


def environmentNames() raises -> List[String]:
    var address = environment_address()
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
    comptime if _LINUX:
        linux.setName(text)
    else:
        darwin.setName(text)
    title.value = text


def abortProgram() -> Never:
    return external_call["abort", Never]()


def signalProcess(pid: Int32, number: Int32) raises -> Bool:
    if external_call["kill", Int32](pid, number) != 0:
        var code = errno()
        raise failure("kill", code)
    return True


struct MaskLock(Defaultable, Movable):
    var word: UInt32

    def __init__(out self):
        self.word = 0


def writeMask(mut lock: MaskLock, mask: UInt32) -> UInt32:
    comptime if _LINUX:
        return external_call["umask", UInt32](mask)
    else:
        return darwin.setMask(lock.word, mask, False)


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


def processAge() raises -> Float64:
    return process_age()


def executablePath() raises -> String:
    comptime if _LINUX:
        return linux.executablePath()
    else:
        return darwin.executablePath()


def memoryNumbers() raises -> Array[Int64, 5]:
    comptime if _LINUX:
        return linux.memoryNumbers()
    else:
        return darwin.memoryNumbers()


def readMask(mut lock: MaskLock) raises -> UInt32:
    comptime if _LINUX:
        return linux.readMask()
    else:
        return darwin.setMask(lock.word, 0, True)
