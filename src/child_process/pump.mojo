from std.ffi import external_call
from ..process import monotonicTime
from ..system.errors import EAGAIN, EINTR, errno, failure
from ..system.write import write_once
from .launch import Process


# At most one successful read per turn. The caller waits again for readability.
def receive(mut process: Process, index: Int) raises -> Bool:
    var fd = process.pipes.ends[index]
    if fd < 0:
        return True
    ref result = process.outputs[index - 1]
    var start = len(result)
    var space = min(65536, process.limit - start + 1)
    result.resize(unsafe_uninit_length=start + space)
    while True:
        var count = external_call["read", Int](fd, result.unsafe_ptr().unsafe_offset(start), space)
        if count >= 0:
            result.shrink(start + count)
            if start + count > process.limit:
                result.shrink(process.limit)
                if not process.error:
                    process.error = "ENOBUFS"
                    _ = process.send(process.signal)
            elif count > 0:
                return False
            process.pipes.close(index)
            return True
        var code = errno()
        if code != EINTR:
            result.shrink(start)
            if code == EAGAIN:
                return False
            raise failure("read", code)


def _write_some(mut process: Process, data: Span[UInt8, _], mut offset: Int) raises:
    var fd = process.pipes.ends[0]
    if fd < 0:
        return
    if offset < len(data):
        var parts: Array[Int, 2] = [Int(data.unsafe_ptr().unsafe_offset(offset)), len(data) - offset]
        var sent = write_once(fd, Span(parts), Int32(1))
        if sent < 0:
            var code = Int32(-sent)
            if code == EINTR or code == EAGAIN:
                return
            if code != 32:  # EPIPE: the child no longer reads.
                raise failure("write", code)
        else:
            offset += sent
            if offset < len(data):
                return
    process.pipes.close(0)


@fieldwise_init
struct _Watch(TrivialRegisterPassable):
    var descriptor: Int32
    var events: Int16
    var ready: Int16


def _timeout(mut child: Process, mut deadline: Int64) raises -> Int32:
    if deadline == 0 or child.fd < 0:
        return -1
    var remaining = deadline - monotonicTime()
    if remaining > 0:
        return Int32(min(Int64(2147483647), (remaining + 999999) // 1000000))
    deadline = 0
    _ = child.send(child.signal)
    return -1


def pump(mut child: Process, data: Span[UInt8, _], timeout: UInt32) raises:
    if child.pid < 0:
        return
    var deadline = monotonicTime() + Int64(timeout) * 1000000 if timeout else Int64(0)
    var offset = 0
    _write_some(child, data, offset)
    while child.fd >= 0 or child.pipes.ends[1] >= 0 or child.pipes.ends[2] >= 0:
        var delay = _timeout(child, deadline)
        var watches: Array[_Watch, 4] = [
            _Watch(child.pipes.ends[0], 4, 0), _Watch(child.pipes.ends[1], 1, 0),
            _Watch(child.pipes.ends[2], 1, 0), _Watch(child.fd, 1, 0),
        ]
        if external_call["poll", Int32](watches.unsafe_ptr(), UInt(4), delay) < 0:
            var saved = errno()
            if saved == EINTR:
                continue
            raise failure("poll", saved)
        if watches[0].ready:
            _write_some(child, data, offset)
        for index in range(1, 3):
            if watches[index].ready:
                _ = receive(child, index)
        if watches[3].ready:
            child.wait()
            child.pipes.close(0)
