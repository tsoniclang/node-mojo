# The error of a call of the system, and texts for and from the C library.
from .errno import clear_errno, describe, errno, failure
from .errno import EAGAIN, EEXIST, EINTR, EINVAL, EISDIR, ELOOP, ENOENT, ENOSYS, ENOTDIR, EOPNOTSUPP, EXDEV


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
