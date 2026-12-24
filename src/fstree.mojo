# Folders: create with parents, list, remove with the contents.
from std.ffi import external_call

from .fsfile import O_CLOEXEC, O_DIRECTORY, O_NOFOLLOW, O_RDONLY, StatBuffer
from .fsfile import close_descriptor, is_folder_mode, mode_of, open_path
from .syserror import EEXIST, EISDIR, ELOOP, ENOENT, ENOTDIR, clear_errno, copied, errno, failure, terminated

comptime AT_REMOVEDIR = Int32(512)


def is_folder(path: String) raises -> Bool:
    var name = terminated(path)
    var info = StatBuffer(fill=0)
    if external_call["stat", Int32](name.unsafe_ptr(), info.unsafe_ptr()) != 0:
        return False
    return is_folder_mode(mode_of(info))


def create(path: String) raises -> Int32:
    """0, or the number of the error."""
    var name = terminated(path)
    if external_call["mkdir", Int32](name.unsafe_ptr(), Int32(0o777)) == 0:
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


def create_with_parents(path: String) raises:
    var code = create(path)
    if code == ENOENT:
        var parent = parent_of(path)
        if parent.byte_length() > 0 and parent != path:
            create_with_parents(parent)
            code = create(path)
    if code == 0 or (code == EEXIST and is_folder(path)):
        return
    raise failure("mkdir", path, code)


def next_entry(stream: Int, path: String) raises -> Int:
    """The address of the next `struct dirent`, or 0 at the end."""
    clear_errno()
    var entry = external_call["readdir", Int](stream)
    if entry == 0 and errno() != 0:
        raise failure("scandir", path, errno())
    return entry


def byte_at(address: Int) -> UInt8:
    return Pointer[UInt8, ImmUnsafeAnyOrigin](unsafe_from_address=address)[]


# A `struct dirent` has its kind at 18 and its name at 19.
def is_dots(entry: Int) -> Bool:
    var name = entry + 19
    var dot = UInt8(ord("."))
    if byte_at(name) != dot:
        return False
    return byte_at(name + 1) == 0 or (byte_at(name + 1) == dot and byte_at(name + 2) == 0)


def names_in(path: String) raises -> List[String]:
    var name = terminated(path)
    var stream = external_call["opendir", Int](name.unsafe_ptr())
    if stream == 0:
        raise failure("scandir", path, errno())
    var result = List[String]()
    try:
        while True:
            var entry = next_entry(stream, path)
            if entry == 0:
                break
            if not is_dots(entry):
                result.append(copied(entry + 19))
    finally:
        _ = external_call["closedir", Int32](stream)
    return result^


def unlink_at(folder: Int32, entry: Int, flags: Int32, path: String, force: Bool) raises:
    if external_call["unlinkat", Int32](folder, entry + 19, flags) != 0:
        var code = errno()
        if not (force and code == ENOENT):
            raise failure("unlink", path + "/" + copied(entry + 19), code)


def remove_at(folder: Int32, entry: Int, path: String, force: Bool) raises:
    """One entry of the open folder. A link is removed and never followed."""
    var kind = byte_at(entry + 18)
    # 4 is a folder, and 0 means that the file system does not say.
    if kind == 4 or kind == 0:
        var flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
        var child = external_call["openat", Int32, num_fixed_args=3](folder, entry + 19, flags)
        if child >= 0:
            empty_folder(child, path + "/" + copied(entry + 19), force)
            unlink_at(folder, entry, AT_REMOVEDIR, path, force)
            return
        var code = errno()
        if code != ENOTDIR and code != ELOOP:
            if force and code == ENOENT:
                return
            raise failure("open", path + "/" + copied(entry + 19), code)
    unlink_at(folder, entry, 0, path, force)


def empty_folder(descriptor: Int32, path: String, force: Bool) raises:
    """Removes everything in the folder and closes the descriptor."""
    var stream = external_call["fdopendir", Int](descriptor)
    if stream == 0:
        var code = errno()
        close_descriptor(descriptor)
        raise failure("scandir", path, code)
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
        raise failure("lstat", path, code)
    if not is_folder_mode(mode_of(info)):
        if external_call["unlink", Int32](name.unsafe_ptr()) != 0:
            var code = errno()
            if not (force and code == ENOENT):
                raise failure("unlink", path, code)
        return
    if not recursive:
        raise failure("rm", path, EISDIR)
    empty_folder(open_path(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW), path, force)
    if external_call["rmdir", Int32](name.unsafe_ptr()) != 0:
        var code = errno()
        if not (force and code == ENOENT):
            raise failure("rmdir", path, code)
