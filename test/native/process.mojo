# The cases of node:process and node:os, through the native functions that process.ts and os.ts call.
from check import check, section
from std.sys.info import CompilationTarget
from std.ffi import external_call, get_errno, set_errno, ErrNo
from tsonic_native.node_mojo.system.signals import SIGURG, SIGWINCH
from tsonic_native.node_mojo.events.signals import SignalSet, receive
from tsonic_native.node_mojo.process.cgroup import hierarchy
from tsonic_native.node_mojo.fs import makeFolder, writeText
from tsonic_native.node_mojo.process.account import username, account_id
from tsonic_native.node_mojo.os import accountFolder, targetArchitecture, machineName, processors
from tsonic_native.node_mojo.system.context import variable, workingFolder
from tsonic_native.node_mojo.system.host import errorRows, signalRows
from tsonic_native.node_mojo.os import cpuSnapshot, totalMemory, freeMemory, systemUptime
from tsonic_native.node_mojo.process.native import writeDescriptor
from tsonic_native.node_mojo.process import (
    parentNumber, userNumber, groupNumber, groupNumbers, processAge, monotonicTime, resourceNumbers,
    cpuNumbers, memoryNumbers, memoryLimit, availableBytes,
    onFirstThread, processNumber, programArguments, MaskLock, readMask, writeMask, executablePath,
)


def shown(value: Optional[String]) -> String:
    return value.value() if value else String("null")


def controllers() raises:
    var root = workingFolder() + "/limited"
    var child = root + "/child"
    _ = makeFolder(child, True)
    var mount = "10 9 0:1 /tenant " + root + " rw - "
    var v2 = mount + "cgroup2 cgroup rw"
    var group = String("0::/tenant/child")
    writeText(child + "/memory.max", "1024", False)
    writeText(child + "/memory.high", "512", False)
    writeText(child + "/memory.current", "100", False)
    writeText(root + "/memory.max", "600", False)
    writeText(root + "/memory.high", "max", False)
    writeText(root + "/memory.current", "500", False)
    check("child soft limit", hierarchy(group, v2, False) == 512)
    check("ancestor usage", hierarchy(group, v2, True) == 100)
    writeText(root + "/memory.high", "400", False)
    check("ancestor soft limit", hierarchy(group, v2, False) == 400)
    check("ancestor over soft limit", hierarchy(group, v2, True) == 0)
    var v1 = mount + "cgroup cgroup rw,memory"
    group = "7:cpu,memory:/tenant/child"
    writeText(child + "/memory.limit_in_bytes", "4096", False)
    writeText(child + "/memory.soft_limit_in_bytes", "3072", False)
    writeText(child + "/memory.usage_in_bytes", "3584", False)
    writeText(root + "/memory.limit_in_bytes", "9223372036854771712", False)
    check("legacy soft limit", hierarchy(group, v1, False) == 3072)
    check("over soft limit", hierarchy(group, v1, True) == 0)
    writeText(root + "/memory.limit_in_bytes", "2048", False)
    writeText(root + "/memory.usage_in_bytes", "2000", False)
    writeText(child + "/memory.usage_in_bytes", "1024", False)
    check("v1 ancestor hard limit", hierarchy(group, v1, False) == 2048)
    check("v1 ancestor usage", hierarchy(group, v1, True) == 48)


def send_signal(number: Int32) -> Int32:
    comptime if CompilationTarget.is_linux():
        return external_call["raise", Int32](number)
    else:
        # EVFILT_SIGNAL observes process delivery. Darwin raise targets just this thread.
        var me = external_call["getpid", Int32]()
        return external_call["kill", Int32](me, number)


def signals() raises:
    var group = SignalSet()
    # SIGURG and SIGWINCH are ignored by default.
    check("first wake", group.install(SIGWINCH))
    check("one watcher", not group.install(SIGURG))
    check("one disposition", not group.install(SIGWINCH))
    set_errno(ErrNo(2))
    receive(SIGWINCH)
    check("handler preserves errno", get_errno().value == 2)
    check("repeat signal", send_signal(SIGWINCH) == 0)
    check("different signal", send_signal(SIGURG) == 0)
    check("first number", group.take() == SIGURG)
    check("second number", group.take() == SIGWINCH)
    check("repeat coalesced", group.take() == 0)
    check("restore one", group.restore(SIGWINCH) == 0)
    check("restored", send_signal(SIGWINCH) == 0 and group.take() == 0)
    check("restore last", group.restore(SIGURG) == 0)
    check("stopped", group.take() == -1)


def host_queries() raises:
    var lock = MaskLock()
    var old = readMask(lock)
    check("query keeps mask", writeMask(lock, old) == old)
    check("executable", executablePath().startswith("/"))
    check("physical memory", totalMemory() > 0 and freeMemory() >= 0)
    check("uptime", systemUptime() > 0)
    var models = List[String]()
    var speeds = List[UInt32]()
    var times = List[Float64]()
    cpuSnapshot(models, speeds, times)
    check("cpu snapshot", len(models) > 0 and len(models) == len(speeds) and len(times) == 5 * len(models))
    var names = List[String]()
    var numbers = List[Int32]()
    signalRows(names, numbers)
    check("signal rows", len(names) == len(numbers) and "SIGURG" in names and "SIGWINCH" in names)
    errorRows(names, numbers)
    check("errno aliases", len(names) == len(numbers) and "ENOTSUP" in names and "EOPNOTSUPP" in names)
    comptime if not CompilationTarget.is_linux():
        check("no cgroups", memoryLimit() == 0)


def main() raises:
    section("process/env")
    writeDescriptor(1, "[" + shown(variable("toString")) + "]\n")
    writeDescriptor(1, "[" + shown(variable("TSONIC_CASE_NOT_SET")) + "]\n")

    section("own")
    var arguments = programArguments()
    check("argv", len(arguments) == 4 and arguments[0] == arguments[1] and arguments[2] == "one two")
    check("argv-unicode", arguments[3] == "é")
    check("cwd", workingFolder().startswith("/"))
    check("env-set", shown(variable("NODE_MOJO_SET")) == "x=y é")
    check("env-empty", shown(variable("NODE_MOJO_EMPTY")) == "")
    check("first-thread", onFirstThread())
    check("ppid", parentNumber() > 0)
    check("age", processAge() >= 0)
    check("clock", monotonicTime() > 0)
    check("rss", memoryNumbers()[0] > 0 and resourceNumbers()[2] > 0)
    check("heap", memoryNumbers()[2] <= memoryNumbers()[1])
    check("cpu", cpuNumbers(False)[0] >= 0 and cpuNumbers(True)[1] >= 0)
    host_queries()
    controllers()
    signals()
    check("uid", account_id(username(userNumber(False)), True) == userNumber(False))
    check("groups", groupNumber(True) in groupNumbers())
    var bound = memoryLimit()
    check("bound", bound == 0 or availableBytes() <= bound)
    check("pid", processNumber() > 0)
    check("arch", targetArchitecture() == "x64" or targetArchitecture() == "arm64")
    check("processors", processors() > 0)
    check("account", accountFolder().startswith("/"))
    check("hostname", machineName().byte_length() > 0)
    var long = String("0123456789") * 20000
    writeDescriptor(2, long)
