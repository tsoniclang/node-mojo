from std.ffi import external_call
from std.memory import ArcPointer
from std.sys.info import CompilationTarget
from tsonic_runtime.loop import Loop
from tsonic_runtime.task import Pending, Work
from ..text.cstring import c_string, copied
from ..system.errno import errno, failure

comptime _linux = CompilationTarget.is_linux()
comptime _FAMILY = 0 if _linux else 1
comptime _UNIX_PATH = 108 if _linux else 104
comptime _ADDR = 3 if _linux else 4
comptime _NUMERICSERV = Int32(1024 if _linux else 4096)
comptime _NAMEREQD = Int32(8 if _linux else 4)
comptime INET = Int32(2)
comptime INET6 = Int32(10 if _linux else 30)
comptime UNIX = Int32(1)


# sockaddr_storage. Expose only the active length to the kernel.
struct Endpoint(Movable):
    var data: Array[UInt8, 128]
    var length: UInt32

    def __init__(out self):
        self.data = Array[UInt8, 128](fill=0)
        self.length = 128

    def family(self) -> Int32:
        return Int32(self.data[_FAMILY])

    def header(mut self, family: Int32, size: UInt32):
        self.length = size
        comptime if not _linux:
            self.data[0] = UInt8(size)
        self.data[_FAMILY] = UInt8(family)

    def name(self) -> String:
        var end = max(2, Int(self.length))
        if end > 2 and self.data[2] != 0 and self.data[end - 1] == 0:
            end -= 1
        return String(from_utf8_lossy=Span(self.data)[2:end])


@fieldwise_init
struct NativeAddress(ImplicitlyCopyable, Identifiable):
    var state: ArcPointer[Endpoint]

    def __is__(self, other: Self) -> Bool:
        return self.state is other.state


def addressFamily(address: NativeAddress) -> Int32:
    var family = address.state[].family()
    return Int32(4 if family == INET else 6 if family == INET6 else 0)


def addressPort(address: NativeAddress) -> UInt16:
    if address.state[].family() == UNIX:
        return 0
    return (UInt16(address.state[].data[2]) << 8) | UInt16(address.state[].data[3])


def addressScope(address: NativeAddress) -> UInt32:
    if address.state[].family() != INET6:
        return 0
    var scope = UInt32(0)
    for i in range(4):
        scope |= UInt32(address.state[].data[24 + i]) << UInt32(8 * i)
    return scope


def addressText(address: NativeAddress) raises -> String:
    ref endpoint = address.state[]
    var family = endpoint.family()
    if family == UNIX:
        return endpoint.name()
    var offset = 4 if family == INET else 8
    var text = Array[UInt8, 46](fill=0)
    if not external_call["inet_ntop", Int](
        family, endpoint.data.unsafe_ptr().unsafe_offset(offset), text.unsafe_ptr(), UInt32(46)
    ):
        var saved = errno()
        raise failure("inet_ntop", saved)
    return c_string(Span(text))


def unixAddress(path: String) raises -> NativeAddress:
    var data = path.as_bytes()
    if not data:
        raise Error("EINVAL: Empty socket path")
    var end = len(data) + (1 if data[0] != 0 else 0)
    comptime if not _linux:
        if data[0] == 0:
            raise Error("EAFNOSUPPORT: Abstract Unix sockets require Linux")
    if end > _UNIX_PATH:
        raise Error("ENAMETOOLONG: Unix socket path is too long")
    var endpoint = Endpoint()
    endpoint.header(UNIX, UInt32(2 + end))
    for i in range(len(data)):
        if i > 0 and data[i] == 0 and data[0] != 0:
            raise Error("ERR_INVALID_ARG_VALUE: NUL in socket path")
        endpoint.data[2 + i] = data[i]
    return NativeAddress(ArcPointer(endpoint^))


def _terminated(text: String) raises -> String:
    if "\0" in text:
        raise Error("ERR_INVALID_ARG_VALUE: NUL in network name")
    return text + "\0"


def scopeIndex(zone: String) raises -> UInt32:
    var name = _terminated(zone)
    var index = external_call["if_nametoindex", UInt32](name.as_bytes().unsafe_ptr())
    if index == 0:
        var saved = errno()
        raise failure("if_nametoindex", saved)
    return index


def numericAddress(host: String, port: UInt16, scope: UInt32) raises -> Optional[NativeAddress]:
    var endpoint = Endpoint()
    var ipv6 = ":" in host
    var family = INET6 if ipv6 else INET
    if not ipv6 and scope != 0:
        return None
    var terminated = _terminated(host)
    var result = external_call["inet_pton", Int32](
        family, terminated.as_bytes().unsafe_ptr(), endpoint.data.unsafe_ptr().unsafe_offset(8 if ipv6 else 4)
    )
    if result == 0:
        return None
    if result < 0:
        var saved = errno()
        raise failure("inet_pton", saved)
    endpoint.header(family, UInt32(28 if ipv6 else 16))
    endpoint.data[2] = UInt8(port >> 8)
    endpoint.data[3] = UInt8(port & 255)
    if scope != 0:
        for i in range(4):
            endpoint.data[24 + i] = UInt8((scope >> UInt32(i * 8)) & 255)
    return NativeAddress(ArcPointer(endpoint^))


def _hints(flags: Int32) -> Int32:
    comptime if _linux:
        return flags | _NUMERICSERV
    else:
        # The shared lookup passes V4MAPPED, ALL and ADDRCONFIG as bits 3, 4 and 5.
        return _NUMERICSERV | (flags & 7) | ((flags & 8) << 8) | ((flags & 16) << 4) | ((flags & 32) << 5)


def _resolver_error(call: StaticString, result: Int32, saved: Int32) -> Error:
    if result == Int32(-11 if _linux else 11):
        return failure(call, saved)
    var code = String("EAI_", result)
    comptime if _linux:
        var names = ("EAI_BADFLAGS", "EAI_NONAME", "EAI_AGAIN", "EAI_FAIL", "EAI_NODATA",
                     "EAI_FAMILY", "EAI_SOCKTYPE", "EAI_SERVICE", "EAI_ADDRFAMILY", "EAI_MEMORY",
                     "EAI_SYSTEM", "EAI_OVERFLOW")
        comptime for index in range(12):
            if result == -Int32(index + 1):
                code = names[index]
    else:
        var names = ("EAI_ADDRFAMILY", "EAI_AGAIN", "EAI_BADFLAGS", "EAI_FAIL", "EAI_FAMILY",
                     "EAI_MEMORY", "EAI_NODATA", "EAI_NONAME", "EAI_SERVICE", "EAI_SOCKTYPE",
                     "EAI_SYSTEM", "EAI_BADHINTS", "EAI_PROTOCOL", "EAI_OVERFLOW")
        comptime for index in range(14):
            if result == Int32(index + 1):
                code = names[index]
    if code == "EAI_NONAME" or code == "EAI_NODATA":
        code = "ENOTFOUND"
    var message = external_call["gai_strerror", Int](result)
    return Error(code + ": " + call + " " + copied(message))


# Darwin places the canonical name before the address pointer. Linux does the reverse.
def _addresses(first: Int) raises -> List[NativeAddress]:
    var found = List[NativeAddress]()
    var at = first
    while at != 0:
        var words = Pointer[Int, ImmUnsafeAnyOrigin](unsafe_from_address=at)
        var length = Pointer[UInt32, ImmUnsafeAnyOrigin](unsafe_from_address=at + 16)[]
        if length < 2 or length > 128 or words[unsafe_offset=_ADDR] == 0:
            raise Error("EAI_FAIL: Invalid address returned by getaddrinfo")
        var data = Pointer[UInt8, ImmUnsafeAnyOrigin](unsafe_from_address=words[unsafe_offset=_ADDR])
        var item = Endpoint()
        item.length = length
        for i in range(Int(length)):
            item.data[i] = data[unsafe_offset=i]
        found.append(NativeAddress(ArcPointer(item^)))
        at = words[unsafe_offset=5]
    return found^


@fieldwise_init
struct Resolve(Work):
    comptime Result = List[NativeAddress]
    var host: String
    var port: UInt16
    var family: Int32
    var datagram: Bool
    var flags: Int32

    def run(deinit self) raises -> Self.Result:
        var name = _terminated(self.host)
        var service = String(self.port, "\0")
        var hints = Array[Int32, 12](fill=0)
        hints[0] = _hints(self.flags)
        hints[1] = INET if self.family == 4 else INET6 if self.family == 6 else 0
        hints[2] = 2 if self.datagram else 1
        var first = 0
        var result = external_call["getaddrinfo", Int32](
            name.as_bytes().unsafe_ptr(), service.as_bytes().unsafe_ptr(),
            hints.unsafe_ptr(), Pointer(to=first)
        )
        if result != 0:
            var saved = errno()
            raise _resolver_error("getaddrinfo", result, saved)
        try:
            return _addresses(first)
        finally:
            external_call["freeaddrinfo", NoneType](first)


def resolveHost(
    mut loop: Loop, var host: String, port: UInt16, family: Int32, datagram: Bool, flags: Int32
) -> Pending[List[NativeAddress]]:
    return loop.work(Resolve(host^, port, family, datagram, flags))


@fieldwise_init
struct Reverse(Work):
    comptime Result = List[String]
    var data: Array[UInt8, 128]
    var length: UInt32

    def run(deinit self) raises -> Self.Result:
        return self._run()

    def _run(self) raises -> Self.Result:
        var hostname = Array[UInt8, 1025](fill=0)
        var service = Array[UInt8, 32](fill=0)
        var result = external_call["getnameinfo", Int32](
            self.data.unsafe_ptr(), self.length,
            hostname.unsafe_ptr(), UInt32(1025), service.unsafe_ptr(), UInt32(32),
            _NAMEREQD
        )
        if result != 0:
            var saved = errno()
            raise _resolver_error("getnameinfo", result, saved)
        return [c_string(Span(hostname)), c_string(Span(service))]


def resolveService(mut loop: Loop, address: NativeAddress) -> Pending[List[String]]:
    # Do not share the loop-owned reference count with the worker.
    return loop.work(Reverse(address.state[].data.copy(), address.state[].length))
