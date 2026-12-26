from std.ffi import external_call
from std.sys.info import CompilationTarget
from .errno import EIO
from .errors import errno, failure, terminated
from ..text.cstring import copied
from .worker import Identity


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
    var symbol: Int
    comptime if CompilationTarget.is_linux():
        symbol = external_call["dlsym", Int](Int(0), "environ\0".as_bytes().unsafe_ptr())
    else:
        symbol = external_call["_NSGetEnviron", Int]()
    if not symbol:
        raise failure("environ", EIO)
    return Pointer[Int, ImmUnsafeAnyOrigin](unsafe_from_address=symbol)[]


struct WorkerState(Defaultable, Movable):
    var identity: Optional[Identity]

    def __init__(out self):
        self.identity = None


def workerIdentity(mut state: WorkerState) raises -> Int32:
    if not state.identity:
        state.identity = Identity()
    return state.identity.value().pid


def takeWorkerChannel(mut state: WorkerState) raises -> Int32:
    _ = workerIdentity(state)
    var fd = state.identity.value().fd
    state.identity.value().fd = -1
    return fd
