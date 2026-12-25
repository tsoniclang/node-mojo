# The functions that process.ts declares.
from std.ffi import external_call
from std.sys import argv, exit

from tsonic_runtime.loop import Loop

from .pipe import write_all
from .syserror import copied, errno, failure, terminated


def writeDescriptor(descriptor: Int32, text: String) raises:
    var code = write_all(descriptor, text.as_bytes())
    if code:
        raise failure("write", code)


def programArguments() -> List[String]:
    """The program twice, as the form says, and then what follows it."""
    var given = argv()
    var result = List[String](capacity=len(given) + 1)
    if len(given) > 0:
        result.append(String(given[0]))
    for argument in given:
        result.append(String(argument))
    return result^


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


def onFirstThread() -> Bool:
    return external_call["gettid", Int32]() == external_call["getpid", Int32]()


def endProgram(code: Int32) -> Never:
    exit(code)


def processNumber() -> Int32:
    return external_call["getpid", Int32]()


def programStatus(mut loop: Loop) -> Optional[Int32]:
    return loop.status


def setProgramStatus(mut loop: Loop, code: Optional[Int32]):
    loop.status = code
