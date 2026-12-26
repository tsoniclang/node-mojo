"""Host descriptor writes for both installed libraries."""

from std.ffi import external_call
from std.sys.info import CompilationTarget
from .errno import EAGAIN, EINTR, EIO, errno
from .linux import write_once as _linux_write
from .macos import write_once as _mac_write

comptime MSG_NOSIGNAL = Int32(0x4000 if CompilationTarget.is_linux() else 0x80000)


@fieldwise_init
struct Poll(TrivialRegisterPassable):
    var descriptor: Int32
    var events: Int16
    var ready: Int16


def poll(requests: Span[mut=True, Poll, _], timeout: Int32) -> Int32:
    # nfds_t is unsigned long on Linux and unsigned int on Darwin.
    comptime if CompilationTarget.is_linux():
        return external_call["poll", Int32](requests.unsafe_ptr(), UInt(len(requests)), timeout)
    else:
        return external_call["poll", Int32](requests.unsafe_ptr(), UInt32(len(requests)), timeout)


def write_once(descriptor: Int32, vectors: Span[Int, _], count: Int32) -> Int:
    comptime if CompilationTarget.is_linux():
        return _linux_write(descriptor, vectors, count)
    else:
        return _mac_write(descriptor, vectors, count)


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
            return EIO
        var code = Int32(-sent)
        if code == EINTR:
            continue
        if code != EAGAIN:
            return code
        var requests: Array[Poll, 1] = [Poll(descriptor, 4, 0)]
        if poll(Span(requests), -1) < 0:
            code = errno()
            if code != EINTR:
                return code
    return 0
