# Linux x86-64. A five-byte header carries the kind and a little-endian uint32 length.
from std.ffi import external_call
from std.collections import Deque
from ..system.descriptor import close_descriptor, O_CLOEXEC
from ..system.errors import errno, failure, EAGAIN, EINTR

comptime _NOSIGNAL = Int32(0x4000)
comptime _CMSG_CLOEXEC = Int32(0x40000000)
comptime _HEADER = 5
comptime _EPIPE = Int32(32)
comptime _ECONNRESET = Int32(104)


@fieldwise_init
struct Descriptor(Movable):
    var fd: Int32

    def __deinit__(deinit self):
        if self.fd >= 0:
            close_descriptor(self.fd)

    def take(mut self) -> Int32:
        var result = self.fd
        self.fd = -1
        return result

    def close(mut self):
        if self.fd >= 0:
            close_descriptor(self.take())


def socket_pair() raises -> Array[Int32, 2]:
    var pair = Array[Int32, 2](fill=-1)
    var flags = Int32(1 | 2048) | O_CLOEXEC  # SOCK_STREAM | SOCK_NONBLOCK
    if external_call["socketpair", Int32](Int32(1), flags, Int32(0), pair.unsafe_ptr()) != 0:
        var saved = errno()
        raise failure("socketpair", saved)
    return pair^


# Linux msghdr references a single iovec and the control buffer for one SCM_RIGHTS.
@fieldwise_init
struct _Message[o: Origin, c: Origin](Movable):
    var name: Int
    var length: Int
    var vector: Pointer[Array[Int, 2], Self.o]
    var count: Int
    var control: Pointer[Array[Int32, 6], Self.c]
    var auxiliary: Int
    var flags: Int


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
            var control: Array[Int32, 6] = [20, 0, 1, 1, self.attachment.fd, 0]
            var length = 24 if self.attachment.fd >= 0 else 0
            var msg = _Message(0, 0, Pointer(to=vector), 1, Pointer(to=control), length, 0)
            var count = external_call["sendmsg", Int](target.fd, Pointer(to=msg), _NOSIGNAL)
            if count > 0:
                self.sent += count
                self.attachment.close()
                continue
            var saved = errno()
            if saved == EAGAIN:
                return 0
            if saved == _EPIPE or saved == _ECONNRESET:
                return -1
            if saved != EINTR:
                raise failure("sendmsg", saved)
        return 1


def _read(fd: Int32, address: Int, length: Int, mut attachment: Descriptor) raises -> Int:
    var vector: Array[Int, 2] = [address, length]
    var control = Array[Int32, 6](fill=0)
    while True:
        var msg = _Message(0, 0, Pointer(to=vector), 1, Pointer(to=control), 24, 0)
        var count = external_call["recvmsg", Int](fd, Pointer(to=msg), _CMSG_CLOEXEC)
        if count >= 0:
            if msg.auxiliary >= 20 and control[2] == 1 and control[3] == 1:
                var received = Descriptor(control[4])
                if control[0] >= 24:
                    close_descriptor(control[5])
                if attachment.fd >= 0 or control[0] != 20:
                    raise Error("ERR_INVALID_TRANSFER_OBJECT: Expected just one port")
                attachment = received^
            if (msg.flags & 8) != 0:
                raise Error("ERR_INVALID_TRANSFER_OBJECT: Truncated control data")
            return count
        var saved = errno()
        if saved == EAGAIN:
            return -1
        if saved == _ECONNRESET:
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
    var delivering: Bool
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
        self.delivering = False
        self.header = Incoming()
        self.sending = None
        self.queued = Deque[Outgoing]()

    def enqueue(mut self, var data: Outgoing) raises -> Bool:
        if self.descriptor.fd < 0 or self.closing:
            raise Error("ERR_CLOSED_MESSAGE_PORT: Message port is closed")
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
