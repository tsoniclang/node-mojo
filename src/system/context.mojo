from std.ffi import external_call
from .errors import errno, failure, terminated
from ..text.cstring import copied


def workingFolder() raises -> String:
    var address = external_call["getcwd", Int](Int(0), Int(0))
    if address == 0:
        var code = errno()
        raise failure("getcwd", code)
    var result = copied(address)
    external_call["free", NoneType](address)
    return result^


def variable(name: String) raises -> Optional[String]:
    var bytes = terminated(name)
    var address = external_call["getenv", Int](bytes.unsafe_ptr())
    if address == 0:
        return None
    return copied(address)


def environment_address() raises -> Int:
    var symbol = external_call["dlsym", Int](Int(0), "environ\0".as_bytes().unsafe_ptr())
    if not symbol:
        raise failure("environ", Int32(5))
    return Pointer[Int, ImmUnsafeAnyOrigin](unsafe_from_address=symbol)[]
