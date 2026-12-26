# Five bytes carry the kind and little-endian UInt32 length on both hosts.
from std.ffi import external_call
from std.collections import Deque
from std.sys.info import CompilationTarget
from ..system.errno import ECONNRESET, EPIPE
from ..system.errors import errno, failure, EAGAIN, EINTR
from .descriptor import Descriptor
from .linux import Linux
from .macos import MacOS


trait Socket:
    @staticmethod
    def pair() raises -> Array[Int32, 2]:
        ...

    @staticmethod
    def send(fd: Int32, vector: Array[Int, 2], attachment: Int32) -> Int:
        ...

    @staticmethod
    def read(fd: Int32, vector: Array[Int, 2], mut attachment: Descriptor) raises -> Int:
        ...


comptime _Socket: Socket = Linux if CompilationTarget.is_linux() else MacOS
comptime _HEADER = 5


def socket_pair() raises -> Array[Int32, 2]:
    return _Socket.pair()


struct Outgoing(Movable):
    var bytes: List[UInt8]
    var attachment: Descriptor
    var sent: Int

    def __init__(out self, tag: UInt8, data: Span[UInt8, _]) raises:
        if len(data) > 4_294_967_295:
            raise Error("ERR_OUT_OF_RANGE: A worker message exceeds the byte list range")
        self.attachment = Descriptor(-1)
        self.sent = 0
        self.bytes = List[UInt8](capacity=_HEADER + len(data))
        self.bytes.append(tag)
        for shift in range(4):
            self.bytes.append(UInt8(len(data) >> (shift * 8)))
        self.bytes.extend(data)

    # -1 peer closed, 0 wait for writability, 1 complete.
    def flush(mut self, target: Descriptor) raises -> Int32:
        while self.sent < len(self.bytes):
            var vector: Array[Int, 2] = [
                Int(self.bytes.unsafe_ptr().unsafe_offset(self.sent)), len(self.bytes) - self.sent
            ]
            var count = _Socket.send(target.fd, vector, self.attachment.fd)
            if count > 0:
                self.sent += count
                self.attachment.close()
                continue
            var saved = errno()
            if saved == EAGAIN:
                return 0
            if saved == EPIPE or saved == ECONNRESET:
                return -1
            if saved != EINTR:
                raise failure("sendmsg", saved)
        return 1


def _read(fd: Int32, address: Int, length: Int, mut attachment: Descriptor) raises -> Int:
    var vector: Array[Int, 2] = [address, length]
    while True:
        var count = _Socket.read(fd, vector, attachment)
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
    var header: Array[UInt8, 5]
    var filled: Int
    var size: Int
    var data: List[UInt8]
    var attachment: Descriptor

    def __init__(out self):
        self.header = Array[UInt8, 5](fill=0)
        self.filled = 0
        self.size = 0
        self.data = List[UInt8]()
        self.attachment = Descriptor(-1)

    # -1 orderly end, 0 wait for readability, 1 one complete packet.
    def receive(mut self, source: Descriptor) raises -> Int32:
        while self.filled < _HEADER:
            var at = Int(self.header.unsafe_ptr().unsafe_offset(self.filled))
            var count = _read(source.fd, at, _HEADER - self.filled, self.attachment)
            if count < 0:
                return 0
            if count == 0:
                if self.filled == 0:
                    return -1
                raise Error("ERR_MESSAGE_PORT_CLOSED: Incomplete worker header")
            self.filled += count
            if self.filled == _HEADER:
                for shift in range(4):
                    self.size |= Int(self.header[shift + 1]) << (shift * 8)
                if self.header[0] > 2:
                    raise Error("ERR_INVALID_ARG_VALUE: Unknown worker message")
        while len(self.data) < self.size:
            var offset = len(self.data)
            var span = min(65536, self.size - offset)
            self.data.resize(unsafe_uninit_length=offset + span)
            var at = Int(self.data.unsafe_ptr().unsafe_offset(offset))
            var count = _read(source.fd, at, span, self.attachment)
            if count <= 0:
                self.data.shrink(offset)
                if count != 0:
                    return 0
                raise Error("ERR_MESSAGE_PORT_CLOSED: Incomplete worker message")
            self.data.shrink(offset + count)
        return 1


@fieldwise_init
struct _Poll(TrivialRegisterPassable):
    var fd: Int32
    var events: Int16
    var ready: Int16


def initial(source: Descriptor) raises -> Incoming:
    var packet = Incoming()
    while True:
        var result = packet.receive(source)
        if result == 1:
            return packet^
        if result < 0:
            raise Error("ERR_WORKER_NOT_RUNNING: Worker data is missing")
        var item = _Poll(source.fd, 1, 0)
        if external_call["poll", Int32](Pointer(to=item), UInt(1), Int32(-1)) < 0:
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

    def enqueue(mut self, var data: Outgoing) raises -> Bool:
        if self.descriptor.fd < 0 or self.closing:
            raise Error("ERR_CLOSED_MESSAGE_PORT: Message port is closed")
        if self.peer_ended:
            return False
        if self.writing:
            self.queued.append(data^)
            return False
        self.sending = data^
        return not self.flush()

    def flush(mut self) raises -> Bool:
        while self.sending:
            var status = self.sending.value().flush(self.descriptor)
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
