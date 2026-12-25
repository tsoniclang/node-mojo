# The functions that fs.ts declares. Files are in fs/file.mojo, folders in fs/tree.mojo.
from std.ffi import external_call

from .file import copy_whole, write_whole
from ..system.descriptor import StatBuffer, mode_of, read_whole
from .tree import AT_SYMLINK_NOFOLLOW, create, create_with_parents, names_in, remove_tree
from .tree import scan_folder
from ..system.errors import EINTR, ENOENT, ENOTDIR, errno, failure, path_failure, terminated
from ..text.cstring import copied

from .copy import CopyPolicy
from ..string_decoder import NativeDecoder

comptime AT_FDCWD = Int32(-100)


def statNumbers(path: String, follow: Bool) raises -> Array[Int64, 4]:
    var found = statOptional(path, follow, True)
    return found.take()


def statOptional(path: String, follow: Bool, required: Bool) raises -> Optional[Array[Int64, 4]]:
    var found = file_stat(path, follow, required, follow)
    if not found:
        return None
    return snapshot(found.value())


def file_stat(path: String, follow: Bool, required: Bool, missing_parent: Bool = False) raises -> Optional[StatBuffer]:
    var name = terminated(path)
    var info = StatBuffer(fill=0)
    var status: Int32
    if follow:
        status = external_call["stat", Int32](name.unsafe_ptr(), info.unsafe_ptr())
    else:
        status = external_call["lstat", Int32](name.unsafe_ptr(), info.unsafe_ptr())
    if status != 0:
        var code = errno()
        if not required and (code == ENOENT or (missing_parent and code == ENOTDIR)):
            return None
        var call: StaticString = "stat" if follow else "lstat"
        raise path_failure(call, path, code)
    return info^


def snapshot(info: StatBuffer) -> Array[Int64, 4]:
    var result = Array[Int64, 4](fill=0)
    result[0] = Int64(mode_of(info))
    result[1] = Int64(info[6])
    result[2] = Int64(info[11])
    result[3] = Int64(info[12])
    return result^


def pathExists(path: String) -> Bool:
    try:
        var name = terminated(path)
        return external_call["access", Int32](name.unsafe_ptr(), Int32(0)) == 0
    except:
        # A text with U+0000 names no file.
        return False


def readBytes(path: String) raises -> List[UInt8]:
    return read_whole(path)


def readText(path: String, encoding: String) raises -> String:
    var data = read_whole(path)
    if encoding == "utf8":
        return String(from_utf8_lossy=data)
    var decoder = NativeDecoder(encoding)
    return decoder.read(Span(data), True)


def writeBytes(path: String, data: Span[UInt8, _], append: Bool) raises:
    write_whole(path, data, append)


def writeText(path: String, data: String, append: Bool) raises:
    write_whole(path, data.as_bytes(), append)


def copyContents(source: String, target: String) raises:
    copy_whole(source, target)


def makeFolder(path: String, parents: Bool) raises -> Optional[String]:
    if parents:
        return create_with_parents(path)
    var code = create(path)
    if code != 0:
        raise path_failure("mkdir", path, code)
    return None


def accessPath(path: String, mode: UInt32) raises:
    var name = terminated(path)
    if mode > UInt32(7):
        raise Error("ERR_OUT_OF_RANGE: The access mode must be between 0 and 7")
    if external_call["access", Int32](name.unsafe_ptr(), Int32(mode)) != 0:
        var code = errno()
        raise path_failure("access", path, code)


def changeMode(path: String, mode: UInt32) raises:
    var name = terminated(path)
    if external_call["chmod", Int32](name.unsafe_ptr(), Int32(mode)) != 0:
        var code = errno()
        raise path_failure("chmod", path, code)


def changeOwner(path: String, uid: Int32, gid: Int32, follow: Bool) raises:
    var name = terminated(path)
    if uid < -1:
        raise Error("ERR_OUT_OF_RANGE: The user ID must be at least -1")
    if gid < -1:
        raise Error("ERR_OUT_OF_RANGE: The group ID must be at least -1")
    var user = UInt32(Int64(uid) & 0xFFFFFFFF)
    var group = UInt32(Int64(gid) & 0xFFFFFFFF)
    var call: StaticString = "chown" if follow else "lchown"
    var status: Int32
    if follow:
        status = external_call["chown", Int32](name.unsafe_ptr(), user, group)
    else:
        status = external_call["lchown", Int32](name.unsafe_ptr(), user, group)
    if status != 0:
        var code = errno()
        raise path_failure(call, path, code)


def changeTimes(path: String, atime: Float64, mtime: Float64, follow: Bool) raises:
    var name = terminated(path)
    var supplied = Array[Float64, 2](fill=0.0)
    supplied[0] = atime
    supplied[1] = mtime
    var times = Array[Int64, 4](fill=0)
    var now = Array[Int64, 2](fill=0)
    if atime < 0 or mtime < 0:
        if external_call["clock_gettime", Int32](Int32(0), now.unsafe_ptr()) != 0:
            var code = errno()
            raise failure("clock_gettime", code)
        now[1] = (now[1] // 1000000) * 1000000
    for index in range(2):
        var seconds = supplied[index]
        if seconds < 0:
            times[2 * index] = now[0]
            times[2 * index + 1] = now[1]
            continue
        if seconds >= 9223372036854775808.0:
            raise Error("ERR_OUT_OF_RANGE: The time in seconds is not representable")
        var whole = Int64(seconds)
        var fraction = seconds - Float64(whole)
        var nanos = Int64(fraction * 1000000000.0)
        if nanos >= 1000000000:
            whole += 1
            nanos -= 1000000000
        times[2 * index] = whole
        times[2 * index + 1] = nanos
    var flags = Int32(0) if follow else AT_SYMLINK_NOFOLLOW
    if external_call["utimensat", Int32](AT_FDCWD, name.unsafe_ptr(), times.unsafe_ptr(), flags) != 0:
        var code = errno()
        raise path_failure("utimensat", path, code)


def makeHardLink(path: String, destination: String) raises:
    var existing = terminated(path)
    var target = terminated(destination)
    if external_call["link", Int32](existing.unsafe_ptr(), target.unsafe_ptr()) != 0:
        var code = errno()
        raise path_failure("link", path, destination, code)


def readLink(path: String) raises -> String:
    var name = terminated(path)
    var size = 256
    var buffer = List[UInt8]()
    while True:
        buffer.resize(unsafe_uninit_length=size)
        var count: Int
        while True:
            count = external_call["readlink", Int](name.unsafe_ptr(), buffer.unsafe_ptr(), size)
            if count >= 0:
                break
            var code = errno()
            if code != EINTR:
                raise path_failure("readlink", path, code)
        if count < size:
            buffer.shrink(count)
            return String(from_utf8_lossy=Span(buffer))
        size *= 2


def removeFolder(path: String) raises:
    var name = terminated(path)
    if external_call["rmdir", Int32](name.unsafe_ptr()) != 0:
        var code = errno()
        raise path_failure("rmdir", path, code)


def truncateFile(path: String, length: Int64) raises:
    var name = terminated(path)
    if external_call["truncate", Int32](name.unsafe_ptr(), Int(length)) != 0:
        var code = errno()
        raise path_failure("truncate", path, code)


def fileSystemNumbers(path: String) raises -> Array[Int64, 7]:
    var name = terminated(path)
    var info = Array[UInt64, 15](fill=0)
    if external_call["statfs", Int32](name.unsafe_ptr(), info.unsafe_ptr()) != 0:
        var code = errno()
        raise path_failure("statfs", path, code)
    var result = Array[Int64, 7](fill=0)
    for index in range(7):
        result[index] = Int64(info[index])
    return result^


def directoryKinds(path: String, mut kinds: List[UInt8]) raises -> List[String]:
    return scan_folder(path, True, kinds)


def makeTemporary(prefix: String) raises -> String:
    var name = terminated(prefix + "XXXXXX")
    if external_call["mkdtemp", Int](name.unsafe_ptr()) == 0:
        var code = errno()
        raise path_failure("mkdtemp", prefix, code)
    return String(from_utf8_lossy=Span(name)[0 : len(name) - 1])


def listFolder(path: String) raises -> List[String]:
    return names_in(path)


def fullPath(path: String) raises -> String:
    var name = terminated(path)
    var address = external_call["realpath", Int](name.unsafe_ptr(), Int(0))
    if address == 0:
        var code = errno()
        raise path_failure("realpath", path, code)
    var result = copied(address)
    external_call["free", NoneType](address)
    return result^


def renameEntry(source: String, target: String) raises:
    var old = terminated(source)
    var new = terminated(target)
    if external_call["rename", Int32](old.unsafe_ptr(), new.unsafe_ptr()) != 0:
        var code = errno()
        raise path_failure("rename", source, target, code)


def makeLink(target: String, path: String) raises:
    var content = terminated(target)
    var name = terminated(path)
    if external_call["symlink", Int32](content.unsafe_ptr(), name.unsafe_ptr()) != 0:
        var code = errno()
        raise path_failure("symlink", target, path, code)


def removeFile(path: String) raises:
    var name = terminated(path)
    if external_call["unlink", Int32](name.unsafe_ptr()) != 0:
        var code = errno()
        raise path_failure("unlink", path, code)


def removeEntry(path: String, force: Bool, recursive: Bool) raises:
    remove_tree(path, force, recursive)


def cpNative(
    source: String, target: String, recursive: Bool, follow: Bool, force: Bool, error_on_exist: Bool,
    timestamps: Bool, verbatim: Bool,
) raises:
    var policy = CopyPolicy(recursive, follow, force, error_on_exist, timestamps, verbatim)
    policy.run(source, target, sync=True)
