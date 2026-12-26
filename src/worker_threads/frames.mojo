from tsonic_runtime.loop import Loop
# Each socket read stops exactly at a field boundary of the current frame.
from std.collections import Deque
from std.sys.info import CompilationTarget
from ..system.errno import ECONNRESET, EPIPE
from ..system.errors import errno, failure, EAGAIN, EINTR
from ..system.write import Poll, poll
from .descriptor import Descriptor, MAX_RIGHTS
from .linux import Linux
from .macos import MacOS


trait Socket:
    @staticmethod
    def pair() raises -> Array[Int32, 2]:
        ...

    @staticmethod
    def send(mut loop: Loop, fd: Int32, vector: Array[Int, 2], mut rights: List[Descriptor]) raises -> Int:
        ...

    @staticmethod
    def read(fd: Int32, vector: Array[Int, 2], mut rights: List[Descriptor]) raises -> Int:
        ...


comptime _Socket: Socket = Linux if CompilationTarget.is_linux() else MacOS
comptime _HEADER = 5
comptime _MAX = 4_294_967_295


def socket_pair() raises -> Array[Int32, 2]:
    return _Socket.pair()


def _word(bytes: List[UInt8], at: Int) -> Int:
    var value = 0
    for shift in range(4):
        value |= Int(bytes[at + shift]) << (shift * 8)
    return value


def _add(mut bytes: List[UInt8], value: Int):
    for shift in range(4):
        bytes.append(UInt8((value >> (shift * 8)) & 255))


def _length(value: Int) raises:
    if value > _MAX:
        raise Error("ERR_OUT_OF_RANGE: A worker message exceeds the byte list range")


struct Outgoing(Movable):
    var bytes: List[UInt8]
    var rights: List[Descriptor]
    var sent: Int

    def __init__(out self, tag: UInt8, data: Span[UInt8, _]) raises:
        _length(len(data))
        self.rights = []
        self.sent = 0
        self.bytes = List[UInt8](capacity=_HEADER + len(data))
        self.bytes.append(tag)
        _add(self.bytes, len(data))
        self.bytes.extend(data)

    def __init__(out self, raw: Span[UInt8, _]):
        self.rights = []
        self.sent = 0
        self.bytes = List[UInt8](capacity=len(raw))
        self.bytes.extend(raw)

    # -1 peer closed, 0 wait for writability, 1 complete.
    def flush(mut self, mut loop: Loop, target: Descriptor) raises -> Int32:
        while self.sent < len(self.bytes):
            var vector: Array[Int, 2] = [
                Int(self.bytes.unsafe_ptr().unsafe_offset(self.sent)), len(self.bytes) - self.sent
            ]
            var count = _Socket.send(loop, target.fd, vector, self.rights)
            if count > 0:
                self.sent += count
                self.rights = []
                continue
            var saved = Int32(-count)
            if saved == EAGAIN:
                return 0
            if saved == EPIPE or saved == ECONNRESET:
                return -1
            if saved != EINTR:
                raise failure("sendmsg", saved)
        return 1


def _read(fd: Int32, address: Int, length: Int, mut rights: List[Descriptor]) raises -> Int:
    var vector: Array[Int, 2] = [address, length]
    while True:
        var count = _Socket.read(fd, vector, rights)
        if count >= 0:
            return count
        var saved = errno()
        if saved == EAGAIN:
            return -1
        if saved == ECONNRESET:
            return 0
        if saved != EINTR:
            raise failure("recvmsg", saved)


struct Incoming(Movable):
    # Retain the exact wire prefix so even a repeated handoff during a
    # partially read length or table needs no decoder-specific encoding.
    var bytes: List[UInt8]
    var rights: List[Descriptor]
    var payload: Int
    var delivered: Bool

    def __init__(out self):
        self.bytes = []
        self.rights = []
        self.payload = 0
        self.delivered = False

    def data(self) -> List[UInt8]:
        var result = List[UInt8](capacity=len(self.bytes) - self.payload)
        result.extend(Span(self.bytes)[self.payload:])
        return result^

    def text(self) raises -> String:
        return String(from_utf8=Span(self.bytes)[self.payload:])

    def _fill(mut self, source: Descriptor, end: Int) raises -> Int32:
        while len(self.bytes) < end:
            var offset = len(self.bytes)
            var size = min(65536, end - offset)
            self.bytes.resize(unsafe_uninit_length=offset + size)
            var at = Int(self.bytes.unsafe_ptr().unsafe_offset(offset))
            var before = len(self.rights)
            var count = _read(source.fd, at, size, self.rights)
            if count <= 0:
                self.bytes.shrink(offset)
                if count < 0:
                    return 0
                if offset == 0:
                    return -1
                raise Error("ERR_MESSAGE_PORT_CLOSED: Incomplete worker frame")
            if offset != 0 and len(self.rights) != before:
                raise Error("ERR_INVALID_TRANSFER_OBJECT: Late worker descriptors")
            self.bytes.shrink(offset + count)
        return 1

    def _state(mut self, source: Descriptor) raises -> Bool:
        if self._fill(source, _HEADER + 4) == 0:
            return False
        var input = _word(self.bytes, _HEADER)
        var next = _HEADER + 4 + input
        if self._fill(source, next + 4) == 0:
            return False
        var output = _word(self.bytes, next)
        var table = next + 4 + output
        if self._fill(source, table + 4) == 0:
            return False
        var count = _word(self.bytes, table)
        if count + 1 != len(self.rights):
            raise Error("ERR_INVALID_TRANSFER_OBJECT: Wrong descriptor count")
        var end = table + 4 + count * 4
        if self._fill(source, end) == 0:
            return False
        var last = -1
        for i in range(count):
            var offset = _word(self.bytes, table + 4 + i * 4)
            if offset == _MAX:
                if last >= 0 or not input:
                    raise Error("ERR_INVALID_TRANSFER_OBJECT: Unexpected input descriptor")
            elif offset < last or offset >= output:
                raise Error("ERR_INVALID_TRANSFER_OBJECT: Bad output descriptor offset")
            else:
                last = offset
        self.payload = end
        return True

    # -1 orderly end, 0 wait for readability, 1 one complete packet.
    def receive(mut self, source: Descriptor) raises -> Int32:
        try:
            var status = self._fill(source, _HEADER)
            if status != 1:
                return status
            if self.bytes[0] > 2:
                raise Error("ERR_INVALID_ARG_VALUE: Unknown worker message")
            if not self.rights:
                self.payload = _HEADER
            elif not self.payload and not self._state(source):
                return 0
            return self._fill(source, self.payload + _word(self.bytes, 1))
        except problem:
            self.rights = []
            raise problem^


def initial(source: Descriptor) raises -> Incoming:
    var packet = Incoming()
    while True:
        var result = packet.receive(source)
        if result == 1:
            return packet^
        if result < 0:
            raise Error("ERR_WORKER_NOT_RUNNING: Worker data is missing")
        var watches: Array[Poll, 1] = [Poll(source.fd, 1, 0)]
        if poll(Span(watches), -1) < 0:
            var saved = errno()
            if saved != EINTR:
                raise failure("poll", saved)


struct Endpoint(Movable):
    var key: Int64
    var descriptor: Descriptor
    var started: Bool
    var writing: Bool
    var closing: Bool
    var peer_ended: Bool
    var header: Incoming
    var sending: Optional[Outgoing]
    var queued: Deque[Outgoing]

    def __init__(out self, fd: Int32, key: Int64):
        self.key = key
        self.descriptor = Descriptor(fd)
        self.started = False
        self.writing = False
        self.closing = False
        self.peer_ended = False
        self.header = Incoming()
        self.sending = None
        self.queued = Deque[Outgoing]()

    def _append(mut self, var data: Outgoing):
        if self.sending:
            self.queued.append(data^)
        else:
            self.sending = data^

    def enqueue(mut self, mut loop: Loop, var data: Outgoing) raises -> Bool:
        if self.descriptor.fd < 0 or self.closing:
            raise Error("ERR_CLOSED_MESSAGE_PORT: Message port is closed")
        if self.peer_ended:
            return False
        self._append(data^)
        if self.writing:
            return False
        try:
            return not self.flush(loop)
        except error:
            self.sending = None
            raise error^

    def flush(mut self, mut loop: Loop) raises -> Bool:
        while self.sending:
            var status = self.sending.value().flush(loop, self.descriptor)
            if status == 0:
                self.writing = True
                return False
            self.sending = None
            if status < 0:
                self.peer_ended = True
                self.queued = Deque[Outgoing]()
                break
            if self.queued:
                self.sending = self.queued.popleft()
        self.writing = False
        if self.closing:
            self.descriptor.close()
        return True

    def retired(mut self):
        self.closing = True
        self.descriptor.close()
        if not self.header.delivered:
            self.header = Incoming()
        self.sending = None
        self.queued = Deque[Outgoing]()


def _output(packet: Outgoing, mut frame: Outgoing, mut offsets: List[Int], base: Int) raises:
    var offset = len(frame.bytes) - base
    _length(offset + len(packet.bytes) - packet.sent)
    if len(frame.rights) + len(packet.rights) > MAX_RIGHTS:
        raise Error("ERR_INVALID_TRANSFER_OBJECT: Too many transferred ports")
    for i in range(len(packet.rights)):
        offsets.append(offset)
        frame.rights.append(packet.rights[i].duplicate())
    frame.bytes.extend(Span(packet.bytes)[packet.sent:])


def take_state(peer: Endpoint, mut frame: Outgoing) raises:
    # Until the carrier accepts the frame, all originals remain with peer.
    var bytes = List[UInt8]()
    swap(bytes, frame.bytes)
    frame.bytes.extend(Span(bytes)[:_HEADER])
    frame.rights.append(peer.descriptor.duplicate())
    var offsets = List[Int]()
    ref input = peer.header
    if input.delivered:
        _add(frame.bytes, 0)
    else:
        _length(len(input.bytes))
        if len(input.rights) >= MAX_RIGHTS:
            raise Error("ERR_INVALID_TRANSFER_OBJECT: Too many transferred ports")
        _add(frame.bytes, len(input.bytes))
        frame.bytes.extend(Span(input.bytes))
        for i in range(len(input.rights)):
            offsets.append(_MAX)
            frame.rights.append(input.rights[i].duplicate())
    _add(frame.bytes, 0)
    var base = len(frame.bytes)
    if peer.sending:
        _output(peer.sending.value(), frame, offsets, base)
    for i in range(len(peer.queued)):
        _output(peer.queued[i], frame, offsets, base)
    var output = len(frame.bytes) - base
    for shift in range(4):
        frame.bytes[base - 4 + shift] = UInt8((output >> (shift * 8)) & 255)
    _add(frame.bytes, len(offsets))
    for offset in offsets:
        _add(frame.bytes, offset)
    frame.bytes.extend(Span(bytes)[_HEADER:])


def start_with_state(mut frame: Incoming, key: Int64) -> Endpoint:
    # The reader checked every length and descriptor offset before dispatch.
    var result = Endpoint(frame.rights[0].take(), key)
    var start = _HEADER + 4
    var end = start + _word(frame.bytes, _HEADER)
    result.header.bytes.extend(Span(frame.bytes)[start:end])
    var base = end + 4
    var table = base + _word(frame.bytes, end)
    var i = 1
    while i < len(frame.rights) and _word(frame.bytes, table + 4 * i) == _MAX:
        result.header.rights.append(Descriptor(frame.rights[i].take()))
        i += 1
    var at = base
    while at < table:
        var first = i
        while i < len(frame.rights) and _word(frame.bytes, table + 4 * i) == at - base:
            i += 1
        var stop = table
        if i < len(frame.rights):
            stop = base + _word(frame.bytes, table + 4 * i)
        var packet = Outgoing(Span(frame.bytes)[at:stop])
        for index in range(first, i):
            packet.rights.append(Descriptor(frame.rights[index].take()))
        result._append(packet^)
        at = stop
    frame.rights = []
    return result^
