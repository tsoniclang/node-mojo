# Reading, writing and copying a whole file. Every descriptor is closed by the function that opened it.
from std.ffi import external_call

from .syserror import EINTR, EINVAL, ENOSYS, EOPNOTSUPP, EXDEV, errno, failure, terminated

comptime O_RDONLY = Int32(0)
comptime O_WRONLY = Int32(1)
comptime O_CREAT = Int32(64)
comptime O_TRUNC = Int32(512)
comptime O_APPEND = Int32(1024)
comptime O_DIRECTORY = Int32(65536)
comptime O_NOFOLLOW = Int32(131072)
comptime O_CLOEXEC = Int32(524288)

# `struct stat` of Linux on x86-64 as 18 words: 0 device, 1 inode, 3 mode (low half), 6 size, 11 and 12 the change of
# the contents.
comptime StatBuffer = Array[UInt64, 18]


def mode_of(info: StatBuffer) -> UInt32:
    return UInt32(info[3] & 0xFFFFFFFF)


def is_folder_mode(mode: UInt32) -> Bool:
    return (mode & 0o170000) == 0o040000


def open_path(path: String, flags: Int32, mode: Int32 = 0) raises -> Int32:
    """The caller closes the descriptor."""
    var name = terminated(path)
    while True:
        var descriptor = external_call["open", Int32, num_fixed_args=2](name.unsafe_ptr(), flags | O_CLOEXEC, mode)
        if descriptor >= 0:
            return descriptor
        var code = errno()
        if code != EINTR:
            raise failure("open", path, code)


def close_descriptor(descriptor: Int32):
    _ = external_call["close", Int32](descriptor)


def close_written(descriptor: Int32, path: String) raises:
    """A file system can report a failed write only here."""
    if external_call["close", Int32](descriptor) != 0:
        var code = errno()
        if code != EINTR:
            raise failure("close", path, code)


def info_of(descriptor: Int32, path: String) raises -> StatBuffer:
    var info = StatBuffer(fill=0)
    if external_call["fstat", Int32](descriptor, info.unsafe_ptr()) != 0:
        raise failure("fstat", path, errno())
    return info^


def read_from(descriptor: Int32, path: String) raises -> List[UInt8]:
    # One byte more than the size, so that the end is found without a larger block. A file of `/proc` has the size 0.
    var size = Int(info_of(descriptor, path)[6])
    var data = List[UInt8]()
    data.resize(unsafe_uninit_length=size + 1 if size > 0 else 4096)
    var used = 0
    while True:
        if used == len(data):
            data.resize(unsafe_uninit_length=2 * used)
        var count = external_call["read", Int](descriptor, data.unsafe_ptr().unsafe_offset(used), len(data) - used)
        if count == 0:
            break
        if count > 0:
            used += count
        else:
            var code = errno()
            if code != EINTR:
                raise failure("read", path, code)
    data.shrink(used)
    return data^


def write_to(descriptor: Int32, data: Span[UInt8, _], path: String) raises:
    var done = 0
    while done < len(data):
        var count = external_call["write", Int](descriptor, data.unsafe_ptr().unsafe_offset(done), len(data) - done)
        if count >= 0:
            done += count
        else:
            var code = errno()
            if code != EINTR:
                raise failure("write", path, code)


def read_whole(path: String) raises -> List[UInt8]:
    var descriptor = open_path(path, O_RDONLY)
    try:
        return read_from(descriptor, path)
    finally:
        close_descriptor(descriptor)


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
                raise failure("copy_file_range", path, code)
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
                raise failure("read", path, code)


def copy_over(source: Int32, info: StatBuffer, path: String) raises:
    var mode = Int32(mode_of(info) & 0o7777)
    var target = open_path(path, O_WRONLY | O_CREAT, mode)
    try:
        var found = info_of(target, path)
        # The same file: emptying the target would empty the source.
        if found[0] != info[0] or found[1] != info[1]:
            if external_call["ftruncate", Int32](target, Int(0)) != 0:
                raise failure("ftruncate", path, errno())
            if external_call["fchmod", Int32](target, mode) != 0:
                raise failure("fchmod", path, errno())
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
