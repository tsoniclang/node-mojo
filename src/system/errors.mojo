# The error of a call of the system, and texts for and from the C library.
from ..network.errors import clear_errno, describe, errno, failure
from ..text.cstring import copied

comptime ENOENT = Int32(2)
comptime EINTR = Int32(4)
comptime EAGAIN = Int32(11)
comptime EEXIST = Int32(17)
comptime EXDEV = Int32(18)
comptime ENOTDIR = Int32(20)
comptime EISDIR = Int32(21)
comptime EINVAL = Int32(22)
comptime ENOSYS = Int32(38)
comptime ELOOP = Int32(40)
comptime EOPNOTSUPP = Int32(95)


def path_failure(call: StaticString, path: String, code: Int32) -> Error:
    return Error(describe(code) + ", " + call + " '" + path + "'")


def path_failure(call: StaticString, source: String, target: String, code: Int32) -> Error:
    return Error(describe(code) + ", " + call + " '" + source + "' -> '" + target + "'")


def terminated(text: String) raises -> List[UInt8]:
    """The bytes of a text with the 0 that the C library expects."""
    var bytes = text.as_bytes()
    var result = List[UInt8](capacity=len(bytes) + 1)
    for byte in bytes:
        if byte == 0:
            raise Error("ERR_INVALID_ARG_VALUE: A path or a name must not contain the character U+0000")
        result.append(byte)
    result.append(0)
    return result^
