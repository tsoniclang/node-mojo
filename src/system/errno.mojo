# The error of a system call.
from std.ffi import ErrNo, external_call, get_errno, set_errno
from ..text.cstring import copied


def errno() -> Int32:
    return Int32(get_errno().value)


def clear_errno():
    set_errno(ErrNo(0))


def describe(code: Int32) -> String:
    """`ENOENT: No such file or directory`."""
    var name = external_call["strerrorname_np", Int](code)
    var text = external_call["strerror", Pointer[UInt8, ImmUnsafeAnyOrigin]](code)
    var known = copied(name) if name != 0 else String("E", code)
    return known + ": " + copied(Int(text))


def failure(call: StaticString, code: Int32) -> Error:
    return Error(describe(code) + ", " + call)
