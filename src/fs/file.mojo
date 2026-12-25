# Whole-file writes and copies.
from std.ffi import external_call

from ..system.descriptor import O_APPEND, O_CREAT, O_RDONLY, O_TRUNC, O_WRONLY, StatBuffer
from ..system.descriptor import close_descriptor, info_of, mode_of, open_path
from ..system.errors import EINTR, EINVAL, ENOSYS, EOPNOTSUPP, EXDEV, errno, path_failure
from ..system.write import write_all


def is_folder_mode(mode: UInt32) -> Bool:
    return (mode & 0o170000) == 0o040000


def close_written(descriptor: Int32, path: String) raises:
    """A file system can report a failed write only here."""
    if external_call["close", Int32](descriptor) != 0:
        var code = errno()
        if code != EINTR:
            raise path_failure("close", path, code)


def write_to(descriptor: Int32, data: Span[UInt8, _], path: String) raises:
    var code = write_all(descriptor, data)
    if code:
        raise path_failure("write", path, code)


def write_whole(path: String, data: Span[UInt8, _], append: Bool) raises:
    var flags = O_WRONLY | O_CREAT | (O_APPEND if append else O_TRUNC)
    var descriptor = open_path(path, flags, 0o666)
    try:
        write_to(descriptor, data, path)
    except error:
        close_descriptor(descriptor)
        raise error^
    close_written(descriptor, path)


def transfer(source: Int32, target: Int32, path: String) raises:
    """From the place where `source` stands to the end of it."""
    while True:
        var moved = external_call["copy_file_range", Int](source, Int(0), target, Int(0), Int(1) << 30, UInt32(0))
        if moved > 0:
            continue
        if moved < 0:
            var code = errno()
            if code == EINTR:
                continue
            if code != EXDEV and code != EINVAL and code != ENOSYS and code != EOPNOTSUPP:
                raise path_failure("copy_file_range", path, code)
        break
    # What the call above did not take: other file systems, and files whose size is not known.
    var block = List[UInt8]()
    block.resize(unsafe_uninit_length=65536)
    while True:
        var count = external_call["read", Int](source, block.unsafe_ptr(), len(block))
        if count == 0:
            break
        if count > 0:
            write_to(target, Span(block)[0:count], path)
        else:
            var code = errno()
            if code != EINTR:
                raise path_failure("read", path, code)


def copy_over(source: Int32, info: StatBuffer, path: String) raises:
    var mode = Int32(mode_of(info) & 0o7777)
    var target = open_path(path, O_WRONLY | O_CREAT, mode)
    try:
        var found = info_of(target, path)
        # The same file: emptying the target would empty the source.
        if found[0] != info[0] or found[1] != info[1]:
            if external_call["ftruncate", Int32](target, Int(0)) != 0:
                var code = errno()
                raise path_failure("ftruncate", path, code)
            if external_call["fchmod", Int32](target, mode) != 0:
                var code = errno()
                raise path_failure("fchmod", path, code)
            transfer(source, target, path)
    except error:
        close_descriptor(target)
        raise error^
    close_written(target, path)


def copy_whole(source: String, target: String) raises:
    var descriptor = open_path(source, O_RDONLY)
    try:
        copy_over(descriptor, info_of(descriptor, source), target)
    finally:
        close_descriptor(descriptor)
