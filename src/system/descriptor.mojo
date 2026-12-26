# Linux descriptors shared by files, process and OS queries, and streams.
from std.ffi import external_call
from .errors import EINTR, errno, failure, path_failure, terminated
from .write import write_once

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


def open_path(path: String, flags: Int32, mode: Int32 = 0) raises -> Int32:
    """The caller closes the descriptor."""
    var name = terminated(path)
    while True:
        var descriptor = external_call["open", Int32, num_fixed_args=2](name.unsafe_ptr(), flags | O_CLOEXEC, mode)
        if descriptor >= 0:
            return descriptor
        var code = errno()
        if code != EINTR:
            raise path_failure("open", path, code)


def close_descriptor(descriptor: Int32):
    _ = external_call["close", Int32](descriptor)


def info_of(descriptor: Int32, path: String) raises -> StatBuffer:
    var info = StatBuffer(fill=0)
    if external_call["fstat", Int32](descriptor, info.unsafe_ptr()) != 0:
        var code = errno()
        raise path_failure("fstat", path, code)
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
                raise path_failure("read", path, code)
    data.shrink(used)
    return data^


def read_whole(path: String) raises -> List[UInt8]:
    var descriptor = open_path(path, O_RDONLY)
    try:
        return read_from(descriptor, path)
    finally:
        close_descriptor(descriptor)


def _flags(flags: String) raises -> Int32:
    comptime read_write = Int32(2)
    comptime sync = Int32(0o4010000)
    comptime exclusive = Int32(0o200)
    comptime writing = O_CREAT | O_TRUNC
    comptime appending = O_CREAT | O_APPEND
    if flags == "r":
        return O_RDONLY
    if flags == "r+":
        return read_write
    if flags == "rs" or flags == "sr":
        return sync | O_RDONLY
    if flags == "rs+" or flags == "sr+":
        return sync | read_write
    if flags == "w":
        return writing | O_WRONLY
    if flags == "w+":
        return writing | read_write
    if flags == "wx" or flags == "xw":
        return writing | exclusive | O_WRONLY
    if flags == "wx+" or flags == "xw+":
        return writing | exclusive | read_write
    if flags == "a":
        return appending | O_WRONLY
    if flags == "a+":
        return appending | read_write
    if flags == "ax" or flags == "xa":
        return appending | exclusive | O_WRONLY
    if flags == "ax+" or flags == "xa+":
        return appending | exclusive | read_write
    if flags == "as" or flags == "sa":
        return appending | sync | O_WRONLY
    if flags == "as+" or flags == "sa+":
        return appending | sync | read_write
    raise Error("ERR_INVALID_ARG_VALUE: Unknown file open flag ", flags)


def read_at(fd: Int32, position: Optional[Int64], dest: Pointer[UInt8, _], count: Int) -> Int:
    if count == 0:
        return 0
    var size: Int
    if position:
        size = external_call["pread", Int](fd, dest, count, position.value())
    else:
        size = external_call["read", Int](fd, dest, count)
    return size if size >= 0 else -Int(errno())


def _read(fd: Int32, position: Optional[Int64], dest: Pointer[UInt8, _], count: Int) raises -> UInt32:
    while True:
        var size = read_at(fd, position, dest, count)
        if size >= 0:
            return UInt32(size)
        if -size != Int(EINTR):
            raise failure("read", Int32(-size))


def write_at(fd: Int32, position: Optional[Int64], data: Span[UInt8, _]) -> Int:
    if not data:
        return 0
    if position:
        var sent = external_call["pwrite", Int](fd, data.unsafe_ptr(), len(data), position.value())
        return sent if sent >= 0 else -Int(errno())
    var vectors: Array[Int, 2] = [Int(data.unsafe_ptr()), len(data)]
    return write_once(fd, Span(vectors), 1)


def _write(fd: Int32, position: Optional[Int64], data: Span[UInt8, _]) raises -> UInt32:
    while True:
        var sent = write_at(fd, position, data)
        if sent >= 0:
            return UInt32(sent)
        if -sent != Int(EINTR):
            raise failure("write", Int32(-sent))
