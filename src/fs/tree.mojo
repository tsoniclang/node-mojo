# Folders: create with parents, list, remove with the contents.
from std.sys.info import CompilationTarget
from std.ffi import external_call

from ..system.descriptor import O_CLOEXEC, O_DIRECTORY, O_NOFOLLOW, O_RDONLY, StatBuffer
from ..system.descriptor import close_descriptor, mode_of, open_path
from .file import is_folder_mode
from ..system.errno import EEXIST, EISDIR, ELOOP, ENOENT, ENOTDIR
from ..system.errors import clear_errno, errno, path_failure, terminated
from ..text.cstring import copied

comptime AT_FDCWD = Int32(-100) if CompilationTarget.is_linux() else Int32(-2)
comptime _MODE = DType.uint32 if CompilationTarget.is_linux() else DType.uint16
comptime AT_REMOVEDIR = Int32(512) if CompilationTarget.is_linux() else Int32(128)
comptime AT_SYMLINK_NOFOLLOW = Int32(256) if CompilationTarget.is_linux() else Int32(32)
comptime _D_TYPE = 18 if CompilationTarget.is_linux() else 20
comptime _D_NAME = _D_TYPE + 1


def is_folder(path: String) raises -> Bool:
    var name = terminated(path)
    var info = StatBuffer(fill=0)
    if external_call["stat", Int32](name.unsafe_ptr(), info.unsafe_ptr()) != 0:
        return False
    return is_folder_mode(mode_of(info))


def create(path: String) raises -> Int32:
    """0, or the number of the error."""
    var name = terminated(path)
    if external_call["mkdirat", Int32](AT_FDCWD, name.unsafe_ptr(), Scalar[_MODE](0o777)) == 0:
        return 0
    return errno()


def parent_of(path: String) raises -> String:
    var bytes = path.as_bytes()
    var slash = UInt8(ord("/"))
    var end = len(bytes)
    while end > 0 and bytes[end - 1] == slash:
        end -= 1
    while end > 0 and bytes[end - 1] != slash:
        end -= 1
    while end > 1 and bytes[end - 1] == slash:
        end -= 1
    return String(from_utf8=bytes[0:end])


def create_with_parents(path: String) raises -> Optional[String]:
    """The first folder created, or None when the path already exists."""
    var code = create(path)
    if code == ENOENT:
        var parent = parent_of(path)
        if parent.byte_length() > 0 and parent != path:
            var first = create_with_parents(parent)
            code = create(path)
            if code == 0:
                if first:
                    return first^
                return String(path)
            if code == EEXIST and is_folder(path):
                return first^
            raise path_failure("mkdir", path, code)
    if code == 0:
        return String(path)
    if code == EEXIST and is_folder(path):
        return None
    raise path_failure("mkdir", path, code)


def next_entry(stream: Int, path: String) raises -> Int:
    """The address of the next `struct dirent`, or 0 at the end."""
    clear_errno()
    var entry = external_call["readdir", Int](stream)
    if entry == 0:
        var code = errno()
        if code != 0:
            raise path_failure("scandir", path, code)
    return entry


def byte_at(address: Int) -> UInt8:
    return Pointer[UInt8, ImmUnsafeAnyOrigin](unsafe_from_address=address)[]


# Both dirent layouts put the name immediately after the kind.
def filename(entry: Int) -> Pointer[UInt8, ImmUnsafeAnyOrigin]:
    return Pointer[UInt8, ImmUnsafeAnyOrigin](unsafe_from_address=entry + _D_NAME)


def is_dots(entry: Int) -> Bool:
    var name = entry + _D_NAME
    var dot = UInt8(ord("."))
    if byte_at(name) != dot:
        return False
    return byte_at(name + 1) == 0 or (byte_at(name + 1) == dot and byte_at(name + 2) == 0)


def kind_of_mode(mode: UInt32) -> UInt8:
    var format = mode & 0o170000
    if format == 0o010000:
        return UInt8(1)
    if format == 0o020000:
        return UInt8(2)
    if format == 0o040000:
        return UInt8(4)
    if format == 0o060000:
        return UInt8(6)
    if format == 0o100000:
        return UInt8(8)
    if format == 0o120000:
        return UInt8(10)
    if format == 0o140000:
        return UInt8(12)
    return UInt8(0)


def scan_folder(path: String, collect_kinds: Bool, mut kinds: List[UInt8]) raises -> List[String]:
    var name = terminated(path)
    var stream = external_call["opendir", Int](name.unsafe_ptr())
    if stream == 0:
        var code = errno()
        raise path_failure("scandir", path, code)
    var result = List[String]()
    var found = List[UInt8]()
    try:
        var folder = Int32(-1)
        if collect_kinds:
            folder = external_call["dirfd", Int32](stream)
            if folder < 0:
                var code = errno()
                raise path_failure("dirfd", path, code)
        while True:
            var entry = next_entry(stream, path)
            if entry == 0:
                break
            if is_dots(entry):
                continue
            result.append(copied(entry + _D_NAME))
            if collect_kinds:
                var kind = byte_at(entry + _D_TYPE)
                if kind == 0:
                    var info = StatBuffer(fill=0)
                    if external_call["fstatat", Int32](folder, filename(entry), info.unsafe_ptr(), AT_SYMLINK_NOFOLLOW) != 0:
                        var code = errno()
                        raise path_failure("fstatat", path, code)
                    kind = kind_of_mode(mode_of(info))
                found.append(kind)
    finally:
        _ = external_call["closedir", Int32](stream)
    if collect_kinds:
        kinds = found^
    return result^


def names_in(path: String) raises -> List[String]:
    var ignored = List[UInt8]()
    return scan_folder(path, False, ignored)


def unlink_at(folder: Int32, entry: Int, flags: Int32, path: String, force: Bool) raises:
    if external_call["unlinkat", Int32](folder, filename(entry), flags) != 0:
        var code = errno()
        if not (force and code == ENOENT):
            raise path_failure("unlink", path + "/" + copied(entry + _D_NAME), code)


def remove_at(folder: Int32, entry: Int, path: String, force: Bool) raises:
    """One entry of the open folder. A link is removed and never followed."""
    var kind = byte_at(entry + _D_TYPE)
    # 4 is a folder, and 0 means that the file system does not say.
    if kind == 4 or kind == 0:
        var flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
        var child = external_call["openat", Int32, num_fixed_args=3](folder, filename(entry), flags)
        if child >= 0:
            empty_folder(child, path + "/" + copied(entry + _D_NAME), force)
            unlink_at(folder, entry, AT_REMOVEDIR, path, force)
            return
        var code = errno()
        if code != ENOTDIR and code != ELOOP:
            if force and code == ENOENT:
                return
            raise path_failure("open", path + "/" + copied(entry + _D_NAME), code)
    unlink_at(folder, entry, 0, path, force)


def empty_folder(descriptor: Int32, path: String, force: Bool) raises:
    """Removes everything in the folder and closes the descriptor."""
    var stream = external_call["fdopendir", Int](descriptor)
    if stream == 0:
        var code = errno()
        close_descriptor(descriptor)
        raise path_failure("scandir", path, code)
    try:
        while True:
            var entry = next_entry(stream, path)
            if entry == 0:
                break
            if not is_dots(entry):
                remove_at(descriptor, entry, path, force)
    finally:
        _ = external_call["closedir", Int32](stream)


def remove_tree(path: String, force: Bool, recursive: Bool) raises:
    var name = terminated(path)
    var info = StatBuffer(fill=0)
    if external_call["lstat", Int32](name.unsafe_ptr(), info.unsafe_ptr()) != 0:
        var code = errno()
        if force and code == ENOENT:
            return
        raise path_failure("lstat", path, code)
    if not is_folder_mode(mode_of(info)):
        if external_call["unlink", Int32](name.unsafe_ptr()) != 0:
            var code = errno()
            if not (force and code == ENOENT):
                raise path_failure("unlink", path, code)
        return
    if not recursive:
        raise path_failure("rm", path, EISDIR)
    empty_folder(open_path(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW), path, force)
    if external_call["rmdir", Int32](name.unsafe_ptr()) != 0:
        var code = errno()
        if not (force and code == ENOENT):
            raise path_failure("rmdir", path, code)
