# Linux process start in seconds since boot and SIGPIPE-safe output.
from std.ffi import external_call
from .errno import EINTR, EIO, EOPNOTSUPP, EPIPE, clear_errno, errno, failure


def start_since_boot() raises -> Float64:
    var text: String
    with open("/proc/self/stat", "r") as file:
        text = file.read()
    # The parenthesized comm field can itself contain closing parentheses.
    var close = text.rfind(")")
    if not close or close.value() + 2 >= text.byte_length():
        raise failure("stat /proc/self/stat", EIO)
    var fields = String(text[byte = close.value() + 2 :]).split(" ")
    if len(fields) <= 19:
        raise failure("stat /proc/self/stat", EIO)
    var ticks = Float64(Int(String(fields[19])))
    clear_errno()
    var frequency = external_call["sysconf", Int](Int32(2))  # _SC_CLK_TCK
    if frequency <= 0:
        var code = errno()
        raise failure("sysconf", code if code else EIO)
    return ticks / Float64(frequency)


comptime _RWF_NOSIGNAL = Int32(0x100)
comptime _SIGPIPE = Int32(13)
comptime _BLOCK = Int32(0)
comptime _SETMASK = Int32(2)
comptime _SignalSet = Array[UInt64, 16]


def _masked(descriptor: Int32, vectors: Span[Int, _], count: Int32) -> Int:
    """One writev. A negative result is the saved error code."""
    var only = _SignalSet(fill=0)
    var before = _SignalSet(fill=0)
    var pending = _SignalSet(fill=0)
    _ = external_call["sigaddset", Int32](only.unsafe_ptr(), _SIGPIPE)
    var status = external_call["pthread_sigmask", Int32](_BLOCK, only.unsafe_ptr(), before.unsafe_ptr())
    if status != 0:
        return -Int(status)
    var sent: Int
    if external_call["sigpending", Int32](pending.unsafe_ptr()) != 0:
        sent = -Int(errno())
    else:
        var had = external_call["sigismember", Int32](pending.unsafe_ptr(), _SIGPIPE)
        sent = external_call["writev", Int](descriptor, vectors.unsafe_ptr(), count)
        if sent < 0:
            sent = -Int(errno())
            if sent == -Int(EPIPE) and had == 0:
                var zero = Array[Int64, 2](fill=0)
                while external_call["sigtimedwait", Int32](only.unsafe_ptr(), Int(0), zero.unsafe_ptr()) < 0:
                    if errno() != EINTR:
                        break
    status = external_call["pthread_sigmask", Int32](_SETMASK, before.unsafe_ptr(), pending.unsafe_ptr())
    return -Int(status) if status != 0 else sent


def write_once(descriptor: Int32, vectors: Span[Int, _], count: Int32) -> Int:
    var sent = external_call["pwritev2", Int](
        descriptor, vectors.unsafe_ptr(), count, Int64(-1), _RWF_NOSIGNAL
    )
    if sent >= 0:
        return sent
    var code = errno()
    if code == EOPNOTSUPP:
        return _masked(descriptor, vectors, count)
    return -Int(code)
