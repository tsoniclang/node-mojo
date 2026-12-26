# The hard and soft memory limits of a Linux cgroup and every visible ancestor.
from std.ffi import external_call
from std.sys.info import CompilationTarget
from ..system.descriptor import O_CLOEXEC, close_descriptor, read_from, read_whole
from ..system.errno import EIO, EINTR, ENOENT, ENOTDIR
from ..system.errors import errno, path_failure, terminated

comptime _UNLIMITED = Int64.max


def _memory(controllers: StringSpan) -> Bool:
    for name in controllers.split(","):
        if name == "memory":
            return True
    return False


def _unescape(path: StringSpan) -> String:
    # The backslash itself must be decoded last.
    return String(path).replace("\\040", " ").replace("\\011", "\t").replace("\\012", "\n").replace("\\134", "\\")


def _group(records: String, unified: Bool) -> String:
    for line in records.split("\n"):
        var parts = line.split(":", maxsplit=2)
        if len(parts) != 3:
            continue
        if (unified and parts[0] == "0" and not parts[1]) or (not unified and _memory(parts[1])):
            return _unescape(parts[2])
    return String()


def _number(path: String, optional: Bool) raises -> Int64:
    var name = terminated(path)
    var file: Int32
    while True:
        file = external_call["open", Int32, num_fixed_args=2](name.unsafe_ptr(), O_CLOEXEC)
        if file >= 0:
            break
        var code = errno()
        if optional and (code == ENOENT or code == ENOTDIR):
            return _UNLIMITED
        if code != EINTR:
            raise path_failure("open", path, code)
    try:
        var data = read_from(file, path)
        var text = StringSpan(unsafe_from_utf8=Span(data)).strip()
        if optional and text == "max":
            return _UNLIMITED
        try:
            var value = Int(String(text))
            if value >= 0:
                return Int64(value)
        except:
            pass
        raise path_failure("read", path, EIO)
    finally:
        close_descriptor(file)


def _amount(folder: String, unified: Bool, remaining: Bool) raises -> Int64:
    var hard = "/memory.max" if unified else "/memory.limit_in_bytes"
    var soft = "/memory.high" if unified else "/memory.soft_limit_in_bytes"
    var usage = "/memory.current" if unified else "/memory.usage_in_bytes"
    var limit = min(_number(folder + hard, True), _number(folder + soft, True))
    # Linux v1 reports the largest whole-page count when a limit is absent.
    if limit == _UNLIMITED or (not unified and limit >= 9223372036854771712):
        return _UNLIMITED
    if not remaining:
        return limit
    return max(Int64(0), limit - _number(folder + usage, False))


def hierarchy(groups: String, mounts: String, remaining: Bool) raises -> Int64:
    var bound = _UNLIMITED
    var unifiedGroup = _group(groups, True)
    var legacyGroup = _group(groups, False)
    for line in mounts.split("\n"):
        var pair = line.split(" - ", maxsplit=1)
        if len(pair) != 2:
            continue
        var fs = pair[1].split(" ")
        if len(fs) < 3:
            continue
        var unified = fs[0] == "cgroup2"
        if not unified and (fs[0] != "cgroup" or not _memory(fs[2])):
            continue
        var group = unifiedGroup if unified else legacyGroup
        if not group or group == "/.." or group.startswith("/../"):
            continue
        var fields = pair[0].split(" ")
        if len(fields) < 5:
            raise path_failure("read", "/proc/self/mountinfo", EIO)
        var root = _unescape(fields[3])
        var mount = _unescape(fields[4])
        var folder = mount.copy()
        if root == "/":
            if group != "/":
                folder += group
        elif group.startswith(root + "/"):
            folder += group[byte = root.byte_length():]
        elif group != root:
            continue
        while True:
            bound = min(bound, _amount(folder, unified, remaining))
            if folder == mount:
                break
            folder.resize(folder.rfind("/").value())
    return bound


def memory_bound(remaining: Bool) raises -> Int64:
    comptime if CompilationTarget.is_linux():
        var groups = read_whole("/proc/self/cgroup")
        var mounts = read_whole("/proc/self/mountinfo")
        return hierarchy(String(from_utf8_lossy=Span(groups)), String(from_utf8_lossy=Span(mounts)), remaining)
    else:
        return Int64.max
