from ..system.libraries import NGHTTP2
from std.ffi import OwnedDLHandle, RTLD
from std.memory import ArcPointer
from .frames import Body, Context, Event, install, provider


def _check(status: Int32) raises:
    if status < 0:
        raise Error(String("ERR_HTTP2_SESSION_ERROR: nghttp2 returned ", status))


def _options(lib: OwnedDLHandle, maximum: UInt32) raises -> Int:
    var create = lib.get_function[Int32]("nghttp2_option_new")
    var manual = lib.get_function[NoneType]("nghttp2_option_set_no_auto_window_update")
    var peers = lib.get_function[NoneType]("nghttp2_option_set_peer_max_concurrent_streams")
    var options = 0
    _check(create(Pointer(to=options)))
    manual(options, Int32(1))
    peers(options, maximum)
    return options


def _start(lib: OwnedDLHandle, ctx: ArcPointer[Context], server: Bool, maximum: UInt32) raises -> Int:
    var create = lib.get_function[Int32]("nghttp2_session_callbacks_new")
    var release = lib.get_function[NoneType]("nghttp2_session_callbacks_del")
    var cleanup = lib.get_function[NoneType]("nghttp2_option_del")
    var name = String("nghttp2_session_server_new2" if server else "nghttp2_session_client_new2")
    var make = lib.get_function[Int32](name)
    var callbacks = 0
    var session = 0
    _check(create(Pointer(to=callbacks)))
    try:
        install(lib, callbacks)
        var options = _options(lib, maximum)
        var status = make(Pointer(to=session), callbacks, Pointer(to=ctx[]), options)
        cleanup(options)
        _check(status)
    finally:
        release(callbacks)
    return session


comptime _Free = def(Int) thin abi(.c)


struct Engine(Movable):
    var lib: OwnedDLHandle
    var free: _Free
    var ctx: ArcPointer[Context]
    var session: Int

    def __init__(out self, server: Bool, maximum: UInt32, limit: UInt32) raises:
        self.lib = OwnedDLHandle(NGHTTP2, RTLD.NOW | RTLD.NODELETE)
        var version = self.lib.get_function[Int]("nghttp2_version")
        if not version(Int32(0x014500)):
            raise Error("ERR_HTTP2_SESSION_ERROR: libnghttp2 1.69 or later is required")
        var release = self.lib.get_symbol[NoneType]("nghttp2_session_del")
        if not release:
            raise Error("ERR_HTTP2_SESSION_ERROR: Missing nghttp2_session_del")
        var address = release.value()
        self.free = Pointer(to=address).unsafe_bitcast[_Free]()[]
        self.ctx = ArcPointer(Context(limit))
        self.session = _start(self.lib, self.ctx, server, maximum)

    def __deinit__(deinit self):
        self._release()

    def _release(self):
        self.free(self.session)


@fieldwise_init
struct NativeSession(ImplicitlyCopyable, Identifiable):
    var refcounted: ArcPointer[Engine]

    def __is__(self, other: Self) -> Bool:
        return self.refcounted is other.refcounted


@fieldwise_init
struct NativeEvent(ImplicitlyCopyable, Identifiable):
    var payload: ArcPointer[Event]

    def __is__(self, other: Self) -> Bool:
        return self.payload is other.payload


def nativeSession(server: Bool, maximum: UInt32, limit: UInt32) raises -> NativeSession:
    return NativeSession(ArcPointer(Engine(server, maximum, limit)))


def nativeSubmit(session: NativeSession, settings: Span[UInt32, _]) raises:
    ref engine = session.refcounted[]
    var submit = engine.lib.get_function[Int32]("nghttp2_submit_settings")
    # A settings entry is the four-byte identifier followed by a uint32 value.
    if len(settings) % 2:
        raise Error("ERR_HTTP2_SESSION_ERROR: Incomplete settings record")
    _check(submit(engine.session, UInt8(0), settings.unsafe_ptr(), len(settings) // 2))


def nativeSettings(session: NativeSession, peer: Bool) raises -> List[UInt32]:
    ref engine = session.refcounted[]
    var name = String("nghttp2_session_get_remote_settings" if peer else "nghttp2_session_get_local_settings")
    var get = engine.lib.get_function[UInt32](name)
    var result = List[UInt32](capacity=6)
    for i in range(1, 7):
        result.append(get(engine.session, Int32(i)))
    return result^


def nativeFeed(session: NativeSession, bytes: Span[UInt8, _]) raises:
    ref engine = session.refcounted[]
    var recv = engine.lib.get_function[Int]("nghttp2_session_mem_recv2")
    var offset = 0
    while offset < len(bytes):
        var accepted = recv(engine.session, bytes.unsafe_ptr().unsafe_offset(offset), len(bytes) - offset)
        if accepted <= 0:
            raise Error(String("ERR_HTTP2_SESSION_ERROR: Invalid HTTP/2 input (", accepted, ")"))
        offset += accepted
    ref ctx = engine.ctx[]
    if ctx.received:
        var credit = engine.lib.get_function[Int32]("nghttp2_session_consume_connection")
        _check(credit(engine.session, ctx.received))
        ctx.received = 0


def nativeOutput(session: NativeSession) raises -> List[UInt8]:
    ref engine = session.refcounted[]
    var send = engine.lib.get_function[Int]("nghttp2_session_mem_send2")
    var output = List[UInt8]()
    while len(output) < 65536:
        var address = 0
        var count = send(engine.session, Pointer(to=address))
        if count == 0:
            break
        if count < 0:
            raise Error(String("ERR_HTTP2_SESSION_ERROR: Invalid HTTP/2 output (", count, ")"))
        var bytes = Pointer[UInt8, ImmUnsafeAnyOrigin](unsafe_from_address=address)
        output.extend(Span[UInt8, ImmUnsafeAnyOrigin](unsafe_ptr=bytes, length=count))
    return output^


def nativeNext(session: NativeSession) raises -> Optional[NativeEvent]:
    ref events = session.refcounted[].ctx[].events
    if not len(events):
        return None
    return NativeEvent(ArcPointer(events.popleft()))


def eventKind(event: NativeEvent) -> UInt32:
    return event.payload[].kind


def eventStream(event: NativeEvent) -> UInt32:
    return UInt32(event.payload[].stream)


def eventCode(event: NativeEvent) -> UInt32:
    return event.payload[].code


def eventBytes(event: NativeEvent) -> List[UInt8]:
    var bytes = List[UInt8]()
    swap(event.payload[].data, bytes)
    return bytes^


def eventFields(event: NativeEvent) -> List[String]:
    var fields = List[String]()
    swap(event.payload[].fields, fields)
    return fields^


@fieldwise_init
struct _NameValue(Movable):
    var name: Int
    var value: Int
    var name_length: Int
    var value_length: Int
    var flags: UInt8


@fieldwise_init
struct _Priority(Movable):
    var parent: Int32
    var weight: Int32
    var exclusive: UInt8


def nativeHeaders(
    session: NativeSession, stream: Int32, fields: Span[String, _], ending: Bool, exclusive: Bool
) raises -> UInt32:
    ref engine = session.refcounted[]
    if len(fields) % 2:
        raise Error("ERR_HTTP2_SESSION_ERROR: Incomplete field record")
    var headers = List[_NameValue](capacity=len(fields) // 2)
    for i in range(0, len(fields), 2):
        ref name = fields[i]
        ref value = fields[i + 1]
        headers.append(_NameValue(
            Int(name.as_bytes().unsafe_ptr()), Int(value.as_bytes().unsafe_ptr()),
            len(name.as_bytes()), len(value.as_bytes()), 0
        ))
    var submit = engine.lib.get_function[Int32]("nghttp2_submit_headers")
    var status: Int32
    if exclusive:
        var priority = _Priority(0, 16, 1)
        status = submit(engine.session, UInt8(ending), stream, Pointer(to=priority), headers.unsafe_ptr(), len(headers), Int(0))
    else:
        status = submit(engine.session, UInt8(ending), stream, Int(0), headers.unsafe_ptr(), len(headers), Int(0))
    _check(status)
    return UInt32(status)


def nativeData(session: NativeSession, stream: UInt32, var bytes: List[UInt8], ending: Bool) raises:
    ref engine = session.refcounted[]
    var submit = engine.lib.get_function[Int32]("nghttp2_submit_data2")
    ref bodies = engine.ctx[].bodies
    var key = Int32(stream)
    if key in bodies:
        raise Error("ERR_HTTP2_STREAM_ERROR: A write is already pending")
    var source = provider()
    _check(submit(engine.session, UInt8(ending), key, Pointer(to=source)))
    bodies[key] = ArcPointer(Body(bytes^))


def nativeConsume(session: NativeSession, stream: UInt32, count: UInt32) raises:
    ref engine = session.refcounted[]
    var consume = engine.lib.get_function[Int32]("nghttp2_session_consume_stream")
    _check(consume(engine.session, Int32(stream), Int(count)))


def nativeReset(session: NativeSession, stream: UInt32, code: UInt32) raises:
    ref engine = session.refcounted[]
    var reset = engine.lib.get_function[Int32]("nghttp2_submit_rst_stream")
    _check(reset(engine.session, UInt8(0), Int32(stream), code))


def nativePing(session: NativeSession, bytes: Span[UInt8, _]) raises:
    ref engine = session.refcounted[]
    if len(bytes) != 8:
        raise Error("ERR_HTTP2_PING_LENGTH: A ping payload must be eight bytes")
    var ping = engine.lib.get_function[Int32]("nghttp2_submit_ping")
    _check(ping(engine.session, UInt8(0), bytes.unsafe_ptr()))


def nativeGoaway(session: NativeSession) raises:
    ref engine = session.refcounted[]
    var last = engine.lib.get_function[Int32]("nghttp2_session_get_last_proc_stream_id")
    var close = engine.lib.get_function[Int32]("nghttp2_submit_goaway")
    _check(close(engine.session, UInt8(0), last(engine.session), UInt32(0), Int(0), Int(0)))
