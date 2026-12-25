"""Linux descriptor writes for both installed libraries."""

from std.ffi import external_call

comptime _EINTR = Int32(4)
comptime _EIO = Int32(5)
comptime _EAGAIN = Int32(11)
comptime _EPIPE = Int32(32)
comptime _EOPNOTSUPP = Int32(95)
comptime _RWF_NOSIGNAL = Int32(0x100)
comptime _SIGPIPE = Int32(13)
comptime _BLOCK = Int32(0)
comptime _SETMASK = Int32(2)
comptime _SignalSet = Array[UInt64, 16]


@fieldwise_init
struct _PollRequest(TrivialRegisterPassable):
    var descriptor: Int32
    var events: Int16
    var found: Int16


def _errno() -> Int32:
    return external_call["__errno_location", Pointer[Int32, MutUntrackedOrigin]]()[]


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
        sent = -Int(_errno())
    else:
        var had = external_call["sigismember", Int32](pending.unsafe_ptr(), _SIGPIPE)
        sent = external_call["writev", Int](descriptor, vectors.unsafe_ptr(), count)
        if sent < 0:
            sent = -Int(_errno())
            if sent == -Int(_EPIPE) and had == 0:
                var zero = Array[Int64, 2](fill=0)
                while external_call["sigtimedwait", Int32](only.unsafe_ptr(), Int(0), zero.unsafe_ptr()) < 0:
                    if _errno() != _EINTR:
                        break
    status = external_call["pthread_sigmask", Int32](_SETMASK, before.unsafe_ptr(), pending.unsafe_ptr())
    return -Int(status) if status != 0 else sent


def write_once(descriptor: Int32, vectors: Span[Int, _], count: Int32) -> Int:
    var sent = external_call["pwritev2", Int](
        descriptor, vectors.unsafe_ptr(), count, Int64(-1), _RWF_NOSIGNAL
    )
    if sent >= 0:
        return sent
    var code = _errno()
    if code == _EOPNOTSUPP:
        return _masked(descriptor, vectors, count)
    return -Int(code)


def write_all(descriptor: Int32, data: Span[UInt8, _], newline: Bool = False) -> Int32:
    """Borrow bytes until return. A second iovec adds a newline without copying the line."""
    var lf = StaticString("\n")
    var vectors: Array[Int, 4] = [Int(data.unsafe_ptr()), len(data), Int(lf.as_bytes().unsafe_ptr()), 1]
    var count = Int32(2) if newline else Int32(1)
    var remaining = len(data) + Int(newline)
    while remaining > 0:
        var sent = write_once(descriptor, Span(vectors), count)
        if sent > 0:
            remaining -= sent
            if remaining == 0:
                break
            vectors[0] += sent
            vectors[1] -= sent
            continue
        if sent == 0:
            return _EIO
        var code = Int32(-sent)
        if code == _EINTR:
            continue
        if code != _EAGAIN:
            return code
        var request = _PollRequest(descriptor, 4, 0)
        if external_call["poll", Int32](Pointer(to=request), UInt(1), Int32(-1)) < 0:
            code = _errno()
            if code != _EINTR:
                return code
    return 0
