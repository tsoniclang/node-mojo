from std.ffi import external_call
from std.memory import ArcPointer
from tsonic_runtime.loop import Loop
from tsonic_runtime.task import Pending
from ..events.wake import NativeSignal
from ..network.address import numericAddress, addressFamily, INET, INET6
from ..text.cstring import copied, c_string
from .channel import Channel, Settings, check


@fieldwise_init
struct ResolverRef(ImplicitlyCopyable, Identifiable):
    var settings: ArcPointer[Settings]

    def __is__(self, other: Self) -> Bool:
        return self.settings is other.settings

    def getServers(self) raises -> List[String]:
        var channel = Channel(self.settings)
        channel.configure()
        return channel.servers()

    def cancel(self, mut loop: Loop):
        for entry in self.settings[].active:
            if entry[].status < 0 and not entry[].cancelled:
                entry[].cancelled = True
                if entry[].wake:
                    entry[].wake.value().wake(loop)


struct Defaults(Defaultable, Movable):
    var resolver: ResolverRef
    var order: String

    def __init__(out self):
        self.resolver = ResolverRef(ArcPointer(Settings()))
        self.order = "verbatim"


def currentResolver(mut defaults: Defaults) -> ResolverRef:
    return defaults.resolver


def defaultOrder(mut defaults: Defaults) -> String:
    return defaults.order.copy()


def setOrder(mut defaults: Defaults, order: String):
    defaults.order = order.copy()


def createResolverNative(timeout: Optional[Int32], tries: Optional[UInt32]) raises -> ResolverRef:
    var delay = timeout.value() if timeout else Int32(-1)
    var count = tries.value() if tries else UInt32(4)
    if delay < -1 or count < 1 or count > 2147483647:
        raise Error("ERR_OUT_OF_RANGE: Invalid timeout or tries")
    return ResolverRef(ArcPointer(Settings(delay, Int32(count))))


def resolverSetLocalAddressNative(resolver: ResolverRef, ipv4: String, ipv6: Optional[Pointer[String, ImmUnsafeAnyOrigin]]) raises:
    var four = numericAddress(ipv4, 0, 0)
    if not four or addressFamily(four.value()) != 4:
        raise Error("ERR_INVALID_ARG_VALUE: Invalid local IPv4 address")
    var six = numericAddress(ipv6.value()[] if ipv6 else String("::"), 0, 0)
    if not six or addressFamily(six.value()) != 6:
        raise Error("ERR_INVALID_ARG_VALUE: Invalid local IPv6 address")
    resolver.settings[].ipv4 = four^
    resolver.settings[].ipv6 = six^


def _invalid_server() -> Error:
    return Error("ERR_INVALID_IP_ADDRESS: Invalid DNS server address")


def _server(entry: String) raises -> String:
    # c-ares accepts a list in a single field. Validate one numeric endpoint
    # before joining the fields so its separators never change the list.
    if not entry or "\0" in entry:
        raise _invalid_server()
    var host = entry.copy()
    var end = entry.byte_length()
    var bracket = entry.startswith("[")
    if bracket:
        var close = entry.find("]")
        if not close:
            raise _invalid_server()
        end = close.value() + 1
        host = String(entry[byte=1:end-1])
    else:
        var colon = entry.find(":")
        if colon and not entry.find(":", colon.value() + 1):
            end = colon.value()
            host = String(entry[byte=:end])
    var address = numericAddress(host, 0, 0)
    if not address or (bracket and addressFamily(address.value()) != 6):
        raise _invalid_server()
    var bytes = entry.as_bytes()
    if end == len(bytes):
        return host^
    if bytes[end] != 58 or end + 1 == len(bytes):
        raise _invalid_server()
    var port = 0
    for i in range(end + 1, len(bytes)):
        if bytes[i] < 48 or bytes[i] > 57:
            raise _invalid_server()
        port = port * 10 + Int(bytes[i]) - 48
        if port > 65535:
            raise Error("ERR_SOCKET_BAD_PORT: Port must be in range 0 to 65535")
    if not port:
        return host^
    return String("[", host, "]:", port) if bracket else String(host, ":", port)


def resolverSetServersNative(resolver: ResolverRef, servers: Span[String, _]) raises:
    var csv = String()
    for server in servers:
        if csv:
            csv += ","
        csv += _server(server)
    csv += "\0"
    var candidate = Channel(resolver.settings)
    candidate.set_servers(csv)
    resolver.settings[].servers = csv^


@fieldwise_init
struct Query(ImplicitlyCopyable, Identifiable):
    var channel: ArcPointer[Channel]

    def __is__(self, other: Self) -> Bool:
        return self.channel is other.channel

    def record(self, index: UInt32) raises -> Int:
        ref channel = self.channel[]
        var get = channel.lib[].handle.get_function[Int]("ares_dns_record_rr_get_const")
        var item = get(channel.context[].answer, Int32(1), Int(index))
        if not item:
            raise Error("EBADRESP: Missing DNS record")
        return item


def beginQuery(resolver: ResolverRef, name: String, kind: Int32) raises -> Query:
    var channel = ArcPointer(Channel(resolver.settings))
    channel[].start(name, kind)
    return Query(channel^)


def complete(query: Query) -> Bool:
    return query.channel[].context[].status >= 0


def listenForCancel(query: Query, signal: NativeSignal):
    query.channel[].context[].wake = signal.signal


def interestCount(query: Query) -> UInt32:
    return UInt32(len(query.channel[].context[].sockets))


def readiness(mut loop: Loop, query: Query, index: UInt32) raises -> Pending[NoneType]:
    if not index:
        return loop.sleep(query.channel[].timeout())
    var fd = query.channel[].context[].sockets[Int(index) - 1]
    if fd < 0:
        return loop.writable(~fd)
    return loop.readable(fd)


def advance(query: Query, index: UInt32) raises:
    query.channel[].process(index)


def checkAnswer(query: Query) raises:
    ref context = query.channel[].context[]
    check(context.status)
    if not context.answer:
        raise Error("ENODATA: No records in DNS answer")


def answerCount(query: Query) raises -> UInt32:
    ref channel = query.channel[]
    var count = channel.lib[].handle.get_function[Int]("ares_dns_record_rr_cnt")
    return UInt32(count(channel.context[].answer, Int32(1)))


def answerKind(query: Query, index: UInt32) raises -> UInt32:
    var kind = query.channel[].lib[].handle.get_function[UInt32]("ares_dns_rr_get_type")
    return kind(query.record(index))


def answerTtl(query: Query, index: UInt32) raises -> UInt32:
    var ttl = query.channel[].lib[].handle.get_function[UInt32]("ares_dns_rr_get_ttl")
    return ttl(query.record(index))


def answerNumber(query: Query, index: UInt32, key: UInt32) raises -> UInt32:
    var kind = answerKind(query, index)
    var field = kind * 100 + key
    ref lib = query.channel[].lib[].handle
    if kind == 6:  # SOA
        var word = lib.get_function[UInt32]("ares_dns_rr_get_u32")
        return word(query.record(index), field)
    if kind == 52 or kind == 257:  # TLSA, CAA
        var byte = lib.get_function[UInt8]("ares_dns_rr_get_u8")
        return UInt32(byte(query.record(index), field))
    var short = lib.get_function[UInt16]("ares_dns_rr_get_u16")
    return UInt32(short(query.record(index), field))


comptime _Bytes = Pointer[UInt8, ImmUnsafeAnyOrigin]


def answerText(query: Query, index: UInt32, key: UInt32) raises -> String:
    var field = answerKind(query, index) * 100 + key
    ref lib = query.channel[].lib[].handle
    if field == 25703:  # CAA value is counted binary data.
        var data = lib.get_function[Int]("ares_dns_rr_get_bin")
        var length = 0
        var value = data(query.record(index), field, Pointer(to=length))
        if not length:
            return ""
        var bytes = _Bytes(unsafe_from_address=value)
        return String(from_utf8_lossy=Span[UInt8, ImmUnsafeAnyOrigin](unsafe_ptr=bytes, length=length))
    var text = lib.get_function[Int]("ares_dns_rr_get_str")
    var address = text(query.record(index), field)
    return copied(address) if address else String()


def answerAddress(query: Query, index: UInt32) raises -> String:
    var kind = answerKind(query, index)
    var name = String("ares_dns_rr_get_addr" if kind == 1 else "ares_dns_rr_get_addr6")
    var get = query.channel[].lib[].handle.get_function[Int](name)
    var address = get(query.record(index), kind * 100 + 1)
    var text = Array[UInt8, 46](fill=0)
    if not address or not external_call["inet_ntop", Int](
        INET if kind == 1 else INET6, _Bytes(unsafe_from_address=address), text.unsafe_ptr(), UInt32(46)
    ):
        raise Error("EBADRESP: Invalid DNS address")
    return c_string(Span(text))


def answerEntries(query: Query, index: UInt32) raises -> List[String]:
    ref lib = query.channel[].lib[].handle
    var count = lib.get_function[Int]("ares_dns_rr_get_abin_cnt")
    var part = lib.get_function[Int]("ares_dns_rr_get_abin")
    var record = query.record(index)
    var fields = List[String]()
    for i in range(count(record, UInt32(1601))):
        var length = 0
        var address = part(record, UInt32(1601), i, Pointer(to=length))
        if not length:
            fields.append("")
            continue
        var bytes = _Bytes(unsafe_from_address=address)
        fields.append(String(from_utf8_lossy=Span[UInt8, ImmUnsafeAnyOrigin](unsafe_ptr=bytes, length=length)))
    return fields^


def answerBytes(query: Query, index: UInt32) raises -> List[UInt8]:
    var data = query.channel[].lib[].handle.get_function[Int]("ares_dns_rr_get_bin")
    var length = 0
    var address = data(query.record(index), UInt32(5204), Pointer(to=length))
    var result = List[UInt8](capacity=length)
    if length:
        var bytes = _Bytes(unsafe_from_address=address)
        result.extend(Span[UInt8, ImmUnsafeAnyOrigin](unsafe_ptr=bytes, length=length))
    return result^
