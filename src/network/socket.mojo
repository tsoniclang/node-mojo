from std.ffi import external_call
from std.memory import ArcPointer
from tsonic_runtime.loop import Loop
from tsonic_runtime.task import Pending
from .address import Endpoint, INET, INET6, UNIX, NativeAddress, addressScope
from ..system.errno import errno, failure

comptime _FLAGS = Int32(0o2000000 | 0o4000)  # SOCK_CLOEXEC | SOCK_NONBLOCK
comptime _NOSIGNAL = Int32(0x4000)
comptime _EINTR = Int32(4)
comptime _AGAIN = Int32(11)
comptime _PROTOCOL = Int32(71)
comptime _ABORTED = Int32(103)
comptime _RESET = Int32(104)
comptime _DISCONNECTED = Int32(107)
comptime _HERE = Int32(-100)


def _close(fd: Int32):
    if fd >= 0:
        _ = external_call["close", Int32](fd)


# On Linux x86-64 stat occupies 144 bytes. Retain dev and ino only.
def _stat(folder: Int32, path: String, mut info: Array[UInt64, 18]) -> Int32:
    return external_call["fstatat", Int32](
        folder, path.as_bytes().unsafe_ptr(), info.unsafe_ptr(), Int32(256)
    )


struct _Bound(Movable):
    var folder: Int32
    var path: String
    var device: UInt64
    var inode: UInt64

    def __init__(out self, var path: String) raises:
        var folder = _HERE
        if not path.startswith("/"):
            folder = external_call["open", Int32, num_fixed_args=2](
                ".\0".as_bytes().unsafe_ptr(), Int32(0o10000000 | 0o2000000 | 0o200000)
            )
            if folder < 0:
                var saved = errno()
                raise failure("open", saved)
        self.folder = folder
        self.path = path + "\0"
        self.device = 0
        self.inode = 0

    def remember(mut self) raises:
        var info = Array[UInt64, 18](fill=0)
        if _stat(self.folder, self.path, info) != 0:
            var saved = errno()
            raise failure("fstatat", saved)
        if info[3] & 0o170000 != 0o140000:
            raise Error("ENOTSOCK: Bound pathname is no longer a socket")
        self.device = info[0]
        self.inode = info[1]

    def __deinit__(deinit self):
        self._release()

    def _release(self):
        var info = Array[UInt64, 18](fill=0)
        if self.inode and _stat(self.folder, self.path, info) == 0:
            if self.device == info[0] and self.inode == info[1] and info[3] & 0o170000 == 0o140000:
                _ = external_call["unlinkat", Int32](self.folder, self.path.as_bytes().unsafe_ptr(), Int32(0))
        _close(self.folder)


@fieldwise_init
struct _Socket(Movable):
    var fd: Int32
    var family: Int32
    var bound: Optional[_Bound]

    def __deinit__(deinit self):
        _close(self.fd)


@fieldwise_init
struct NativeSocket(ImplicitlyCopyable, Identifiable):
    var state: ArcPointer[_Socket]

    def __is__(self, other: Self) -> Bool:
        return self.state is other.state

    def descriptor(self) raises -> Int32:
        if self.state[].fd < 0:
            raise Error("EBADF: Socket is closed")
        return self.state[].fd


def socketOpen(family: Int32, datagram: Bool) raises -> NativeSocket:
    if family != 0 and family != 4 and family != 6:
        raise Error("EAFNOSUPPORT: Invalid socket family")
    var af = INET if family == 4 else INET6 if family == 6 else UNIX
    var kind = Int32(2 if datagram else 1) | _FLAGS
    var fd = external_call["socket", Int32](af, kind, Int32(0))
    if fd < 0:
        var saved = errno()
        raise failure("socket", saved)
    return NativeSocket(ArcPointer(_Socket(fd, af, None)))


def socketClosed(sock: NativeSocket) -> Bool:
    return sock.state[].fd < 0


def socketIdle(sock: NativeSocket) -> Bool:
    var fd = sock.state[].fd
    if fd < 0:
        return False
    var byte = UInt8(0)
    while True:
        # MSG_PEEK | MSG_DONTWAIT. Never consume a byte during a pool check.
        var got = external_call["recv", Int](fd, Pointer(to=byte), Int(1), Int32(0x42))
        if got >= 0:
            return False
        var saved = errno()
        if saved != _EINTR:
            return saved == _AGAIN


def socketClose(mut loop: Loop, sock: NativeSocket):
    var fd = sock.state[].fd
    if fd < 0:
        return
    sock.state[].fd = -1
    loop.interrupt(fd)
    _close(fd)
    sock.state[].bound = None


def socketBind(sock: NativeSocket, address: NativeAddress) raises:
    var fd = sock.descriptor()
    ref addr = address.state[]
    var path: Optional[_Bound] = None
    if addr.family() == UNIX and addr.data[2] != 0:
        path = _Bound(addr.name())
    if external_call["bind", Int32](fd, addr.data.unsafe_ptr(), addr.length) != 0:
        var saved = errno()
        raise failure("bind", saved)
    if path:
        path.value().remember()
        sock.state[].bound = path^


def socketName(sock: NativeSocket, peer: Bool) raises -> NativeAddress:
    var fd = sock.descriptor()
    var addr = Endpoint()
    var status: Int32
    if peer:
        status = external_call["getpeername", Int32](fd, addr.data.unsafe_ptr(), Pointer(to=addr.length))
    else:
        status = external_call["getsockname", Int32](fd, addr.data.unsafe_ptr(), Pointer(to=addr.length))
    if status != 0:
        var saved = errno()
        if peer:
            raise failure("getpeername", saved)
        raise failure("getsockname", saved)
    return NativeAddress(ArcPointer(addr^))


def socketListen(sock: NativeSocket, backlog: Int32) raises:
    if external_call["listen", Int32](sock.descriptor(), backlog) != 0:
        var saved = errno()
        raise failure("listen", saved)


def socketAccept(sock: NativeSocket) raises -> Optional[NativeSocket]:
    var listener = sock.descriptor()
    while True:
        var fd = external_call["accept4", Int32](listener, Int(0), Int(0), _FLAGS)
        if fd >= 0:
            return NativeSocket(ArcPointer(_Socket(fd, sock.state[].family, None)))
        var saved = errno()
        if saved == _AGAIN:
            return None
        if saved != _EINTR and saved != _PROTOCOL and saved != _ABORTED:
            raise failure("accept", saved)


def socketStart(sock: NativeSocket, address: NativeAddress) raises -> Bool:
    ref addr = address.state[]
    if external_call["connect", Int32](sock.descriptor(), addr.data.unsafe_ptr(), addr.length) == 0:
        return True
    var saved = errno()
    if saved == 115 or saved == _EINTR:  # EINPROGRESS
        return False
    raise failure("connect", saved)


def socketConnected(sock: NativeSocket) raises:
    var code = Int32(0)
    var length = UInt32(4)
    if external_call["getsockopt", Int32](
        sock.descriptor(), Int32(1), Int32(4), Pointer(to=code), Pointer(to=length)
    ) != 0:
        var saved = errno()
        raise failure("getsockopt", saved)
    if code != 0:
        raise failure("connect", code)


def socketDisconnect(sock: NativeSocket) raises:
    var addr = Array[UInt8, 16](fill=0)
    if external_call["connect", Int32](sock.descriptor(), addr.unsafe_ptr(), UInt32(16)) != 0:
        var saved = errno()
        raise failure("connect", saved)


def socketEnd(sock: NativeSocket, closing: Bool = False) raises:
    if external_call["shutdown", Int32](sock.descriptor(), Int32(1)) != 0:
        var saved = errno()
        if closing and (saved == _RESET or saved == _DISCONNECTED):
            return
        raise failure("shutdown", saved)


def socketDelay(mut loop: Loop, milliseconds: UInt32) -> Pending[NoneType]:
    return loop.sleep(UInt64(milliseconds) * 1_000_000)


def socketReadable(mut loop: Loop, sock: NativeSocket) raises -> Pending[NoneType]:
    return loop.readable(sock.descriptor())


def socketWritable(mut loop: Loop, sock: NativeSocket) raises -> Pending[NoneType]:
    return loop.writable(sock.descriptor())


struct StreamBuffer(Defaultable, Movable):
    var data: List[UInt8]

    def __init__(out self):
        self.data = {}


def received(mut data: List[UInt8], count: Int) -> List[UInt8]:
    var short = count * 2 < len(data)
    data.resize(unsafe_uninit_length=count)
    if short:
        var result = List[UInt8](capacity=count)
        result.extend(Span(data))
        return result^
    var full = List[UInt8]()
    swap(data, full)
    return full^


def socketRead(
    mut buffer: StreamBuffer, sock: NativeSocket, count: UInt32, closing: Bool = False
) raises -> Optional[List[UInt8]]:
    var fd = sock.descriptor()
    if not count:
        raise Error("ERR_OUT_OF_RANGE: Read size must be positive")
    if count > 65536:
        var data = List[UInt8]()
        return _read(data, fd, Int(count), closing)
    return _read(buffer.data, fd, Int(count), closing)


def _read(mut data: List[UInt8], fd: Int32, count: Int, closing: Bool) raises -> Optional[List[UInt8]]:
    if data.capacity() != count:
        data = List[UInt8](capacity=count)
    data.resize(unsafe_uninit_length=count)
    while True:
        var got = external_call["recv", Int](fd, data.unsafe_ptr(), len(data), Int32(0))
        if got >= 0:
            return received(data, got)
        var saved = errno()
        if saved == _AGAIN:
            return None
        if closing and (saved == _RESET or saved == _DISCONNECTED):
            return List[UInt8]()
        if saved != _EINTR:
            raise failure("recv", saved)


def socketWrite(sock: NativeSocket, bytes: Span[UInt8, _], offset: UInt32) raises -> UInt32:
    var fd = sock.descriptor()
    if Int(offset) > len(bytes):
        raise Error("ERR_OUT_OF_RANGE: Offset exceeds byte count")
    var rest = bytes[Int(offset):]
    if not rest:
        return 0
    while True:
        var result = external_call["send", Int](fd, rest.unsafe_ptr(), len(rest), _NOSIGNAL)
        if result > 0:
            return UInt32(result)
        if result == 0:
            raise failure("send", 5)
        var saved = errno()
        if saved == _AGAIN:
            return 0
        if saved != _EINTR:
            raise failure("send", saved)


def _set[T: AnyType, o: Origin](
    sock: NativeSocket, level: Int32, option: Int32, data: Pointer[T, o], size: UInt32
) raises:
    if external_call["setsockopt", Int32](sock.descriptor(), level, option, data, size) != 0:
        var saved = errno()
        raise failure("setsockopt", saved)


def _number(sock: NativeSocket, level: Int32, option: Int32, value: Int32) raises:
    _set(sock, level, option, Pointer(to=value), 4)


def socketReuse(sock: NativeSocket, reusePort: Bool) raises:
    _number(sock, 1, 2, 1)
    if reusePort:
        _number(sock, 1, 15, 1)


def socketOnlyV6(sock: NativeSocket, enabled: Bool) raises:
    _number(sock, 41, 26, Int32(enabled))


def socketNoDelay(sock: NativeSocket, enabled: Bool) raises:
    if sock.state[].family != UNIX:
        _number(sock, 6, 1, Int32(enabled))


def socketKeepAlive(sock: NativeSocket, enabled: Bool, milliseconds: UInt32) raises:
    _number(sock, 1, 9, Int32(enabled))
    if enabled and milliseconds >= 1000:
        _number(sock, 6, 4, Int32(milliseconds // 1000))
        _number(sock, 6, 5, 1)
        _number(sock, 6, 6, 10)


def socketReset(sock: NativeSocket) raises:
    var linger = Array[UInt8, 8](fill=0)
    linger[0] = 1
    _set(sock, 1, 13, linger.unsafe_ptr(), 8)


def socketSetBuffer(sock: NativeSocket, send: Bool, size: UInt32) raises:
    _number(sock, 1, Int32(7 if send else 8), Int32(size))


def socketGetBuffer(sock: NativeSocket, send: Bool) raises -> UInt32:
    var size = UInt32(0)
    var length = UInt32(4)
    if external_call["getsockopt", Int32](
        sock.descriptor(), Int32(1), Int32(7 if send else 8), Pointer(to=size), Pointer(to=length)
    ) != 0:
        var saved = errno()
        raise failure("getsockopt", saved)
    return size


def socketTTL(sock: NativeSocket, ttl: UInt32, multicast: Bool) raises:
    if sock.state[].family == INET6:
        _number(sock, 41, Int32(18 if multicast else 16), Int32(ttl))
    else:
        _number(sock, 0, Int32(33 if multicast else 2), Int32(ttl))


def socketFlag(sock: NativeSocket, broadcast: Bool, enabled: Bool) raises:
    if broadcast:
        _number(sock, 1, 6, Int32(enabled))
    elif sock.state[].family == INET6:
        _number(sock, 41, 19, Int32(enabled))
    else:
        _number(sock, 0, 34, Int32(enabled))


def socketMembership(
    sock: NativeSocket, group: NativeAddress, var local: Optional[NativeAddress], add: Bool
) raises:
    var bytes = Array[UInt8, 20](fill=0)
    if sock.state[].family != group.state[].family():
        raise Error("EINVAL: Multicast group has a different address family")
    if sock.state[].family == INET:
        for i in range(4):
            bytes[i] = group.state[].data[4 + i]
            if local:
                bytes[4 + i] = local.value().state[].data[4 + i]
        _set(sock, 0, Int32(35 if add else 36), bytes.unsafe_ptr(), 8)
    else:
        for i in range(16):
            bytes[i] = group.state[].data[8 + i]
        var scope = addressScope(local.value()) if local else addressScope(group)
        for i in range(4):
            bytes[16 + i] = UInt8((scope >> UInt32(i * 8)) & 255)
        _set(sock, 41, Int32(20 if add else 21), bytes.unsafe_ptr(), 20)


@fieldwise_init
struct _Packet(Movable):
    var address: NativeAddress
    var bytes: List[UInt8]


@fieldwise_init
struct NativePacket(ImplicitlyCopyable, Identifiable):
    var state: ArcPointer[_Packet]

    def __is__(self, other: Self) -> Bool:
        return self.state is other.state


def packetAddress(packet: NativePacket) -> NativeAddress:
    return packet.state[].address


def packetData(packet: NativePacket) -> List[UInt8]:
    var data = List[UInt8]()
    swap(data, packet.state[].bytes)
    return data^


# Linux x86-64 msghdr holds the sender, iovec, ancillary data and flags.
@fieldwise_init
struct _Message[o: Origin](Movable):
    var name: Int
    var length: Int
    var vector: Pointer[Array[Int, 2], Self.o]
    var count: Int
    var control: Int
    var auxiliary: Int
    var flags: Int


# Keep the receiving storage borrowed for the entire recvmsg call.
def _receive(fd: Int32, mut bytes: List[UInt8], mut sender: Endpoint) raises -> Int:
    var vector: Array[Int, 2] = [Int(bytes.unsafe_ptr()), len(bytes)]
    var message = _Message(Int(sender.data.unsafe_ptr()), 128, Pointer(to=vector), 1, 0, 0, 0)
    while True:
        var count = external_call["recvmsg", Int](fd, Pointer(to=message), Int32(0))
        if count >= 0:
            sender.length = UInt32(message.length & 0xffffffff)
            if (message.flags & 32) != 0:
                raise Error("EMSGSIZE: Truncated datagram")
            return count
        var saved = errno()
        if saved == _AGAIN:
            return -1
        if saved != _EINTR:
            raise failure("recvmsg", saved)


def socketReceive(mut buffer: StreamBuffer, sock: NativeSocket) raises -> Optional[NativePacket]:
    var fd = sock.descriptor()
    var sender = Endpoint()
    if buffer.data.capacity() < 65536:
        buffer.data = List[UInt8](capacity=65536)
    buffer.data.resize(unsafe_uninit_length=65536)
    var count = _receive(fd, buffer.data, sender)
    if count < 0:
        return None
    var bytes = List[UInt8](capacity=count)
    bytes.extend(Span(buffer.data)[:count])
    var item = _Packet(NativeAddress(ArcPointer(sender^)), bytes^)
    return NativePacket(ArcPointer(item^))


def socketSend(sock: NativeSocket, bytes: Span[UInt8, _], var destination: Optional[NativeAddress]) raises -> Bool:
    return _send(sock, bytes, destination)


def _send(sock: NativeSocket, bytes: Span[UInt8, _], destination: Optional[NativeAddress]) raises -> Bool:
    var fd = sock.descriptor()
    var vector: Array[Int, 2] = [Int(bytes.unsafe_ptr()), len(bytes)]
    var message = _Message(0, 0, Pointer(to=vector), 1, 0, 0, 0)
    if destination:
        message.name = Int(destination.value().state[].data.unsafe_ptr())
        message.length = Int(destination.value().state[].length)
    while True:
        var count = external_call["sendmsg", Int](fd, Pointer(to=message), _NOSIGNAL)
        if count == len(bytes):
            return True
        if count >= 0:
            raise Error("EMSGSIZE: Incomplete datagram")
        var saved = errno()
        if saved == _AGAIN:
            return False
        if saved != _EINTR:
            raise failure("sendmsg", saved)
