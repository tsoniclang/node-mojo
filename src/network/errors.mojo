# The error of a call of the system, and texts for and from the C library.
from std.ffi import external_call

def errno() -> Int32:
    return external_call["__errno_location", Pointer[Int32, MutUnsafeAnyOrigin]]()[]


def clear_errno():
    external_call["__errno_location", Pointer[Int32, MutUnsafeAnyOrigin]]()[] = 0


def c_string(buffer: Span[UInt8, _]) -> String:
    var end = 0
    while end < len(buffer) and buffer[end] != 0:
        end += 1
    return String(from_utf8_lossy=buffer[:end])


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
