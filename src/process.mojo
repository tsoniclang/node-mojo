# The functions that process.ts declares.
from std.ffi import external_call
from std.sys import argv, exit

from .syserror import EAGAIN, EINTR, copied, errno, failure, terminated


@fieldwise_init
struct PollRequest(TrivialRegisterPassable):
    var descriptor: Int32
    var events: Int16
    var found: Int16


def writeDescriptor(descriptor: Int32, text: String) raises:
    """All bytes of the text, without a buffer of the program."""
    var bytes = text.as_bytes()
    var done = 0
    while done < len(bytes):
        var count = external_call["write", Int](descriptor, bytes.unsafe_ptr().unsafe_offset(done), len(bytes) - done)
        if count >= 0:
            done += count
            continue
        var code = errno()
        if code == EAGAIN:
            # A descriptor that another program has set to not wait. 4 is POLLOUT.
            var request = PollRequest(descriptor, 4, 0)
            _ = external_call["poll", Int32](Pointer(to=request), UInt(1), Int32(-1))
        elif code != EINTR:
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
        raise failure("getcwd", errno())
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
