# The error of a call of the system, and texts for and from the C library.
from std.ffi import external_call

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


def errno() -> Int32:
    return external_call["__errno_location", Pointer[Int32, MutUnsafeAnyOrigin]]()[]


def clear_errno():
    external_call["__errno_location", Pointer[Int32, MutUnsafeAnyOrigin]]()[] = 0


def copied(address: Int) -> String:
    """A copy of the C text at this address. Bytes that are no UTF-8 become U+FFFD."""
    var start = Pointer[UInt8, ImmUnsafeAnyOrigin](unsafe_from_address=address)
    var length = external_call["strlen", Int](start)
    return String(from_utf8_lossy=Span[UInt8, ImmUnsafeAnyOrigin](unsafe_ptr=start, length=length))


def describe(code: Int32) -> String:
    """`ENOENT: No such file or directory`."""
    var name = external_call["strerrorname_np", Int](code)
    var text = external_call["strerror", Int](code)
    var known = copied(name) if name != 0 else String("E", code)
    return known + ": " + copied(text)


def failure(call: StaticString, code: Int32) -> Error:
    return Error(describe(code) + ", " + call)


def failure(call: StaticString, path: String, code: Int32) -> Error:
    return Error(describe(code) + ", " + call + " '" + path + "'")


def failure(call: StaticString, source: String, target: String, code: Int32) -> Error:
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
