from std.collections import Deque
from std.ffi import OwnedDLHandle
from std.memory import ArcPointer, unsafe_memcpy

# The callback ABI is from nghttp2/nghttp2.h. The common frame header is
# the prefix of every frame. Only the GOAWAY callback reads its extension.
struct Header(Movable):
    var length: Int
    var stream: Int32
    var kind: UInt8
    var flags: UInt8
    var reserved: UInt8


struct Goaway(Movable):
    var header: Header
    var last: Int32
    var code: UInt32
    var opaque: Int
    var length: Int
    var reserved: UInt8


struct Event(Movable):
    var kind: UInt32
    var stream: Int32
    var code: UInt32
    var fields: List[String]
    var data: List[UInt8]

    def __init__(out self, kind: UInt32, stream: Int32, code: UInt32 = 0):
        self.kind = kind
        self.stream = stream
        self.code = code
        self.fields = {}
        self.data = {}


struct Body(Movable):
    var bytes: List[UInt8]
    var offset: Int

    def __init__(out self, var bytes: List[UInt8]):
        self.bytes = bytes^
        self.offset = 0


struct Context(Movable):
    var events: Deque[Event]
    var fields: List[String]
    var received: Int
    var weight: Int
    var limit: Int
    var bodies: Dict[Int32, ArcPointer[Body]]

    def __init__(out self, limit: UInt32):
        self.events = Deque[Event]()
        self.fields = {}
        self.received = 0
        self.weight = 0
        self.limit = Int(limit)
        self.bodies = {}

    def discard(mut self, stream: Int32):
        if stream in self.bodies:
            try:
                _ = self.bodies.pop(stream)
            except:
                self.events.append(Event(8, stream))


comptime _Frame = Pointer[Header, ImmUnsafeUntrackedOrigin]
comptime _Buffer = Pointer[UInt8, ImmUnsafeAnyOrigin]
comptime _Ctx = Pointer[Context, MutUnsafeUntrackedOrigin]


def _begin(session: Int, frame: _Frame, ctx: _Ctx) abi(.c) -> Int32:
    ctx[].fields.clear()
    ctx[].weight = 0
    if frame[].kind == 5:
        return -521  # NGHTTP2_ERR_TEMPORAL_CALLBACK_FAILURE, reject push
    return 0


def _header(
    session: Int, frame: _Frame, name: _Buffer, nlen: Int, value: _Buffer, vlen: Int,
    flags: UInt8, ctx: _Ctx
) abi(.c) -> Int32:
    ctx[].weight += nlen + vlen + 32
    if ctx[].weight > ctx[].limit:
        return -521
    ctx[].fields.append(String(from_utf8_lossy=Span[UInt8, ImmUnsafeAnyOrigin](unsafe_ptr=name, length=nlen)))
    ctx[].fields.append(String(from_utf8_lossy=Span[UInt8, ImmUnsafeAnyOrigin](unsafe_ptr=value, length=vlen)))
    return 0


def _data(
    session: Int, flags: UInt8, stream: Int32, data: _Buffer, length: Int, ctx: _Ctx
) abi(.c) -> Int32:
    if length:
        ctx[].received += length
        var event = Event(0, stream)
        event.data.extend(Span[UInt8, ImmUnsafeAnyOrigin](unsafe_ptr=data, length=length))
        ctx[].events.append(event^)
    return 0


def _receive(session: Int, frame: _Frame, ctx: _Ctx) abi(.c) -> Int32:
    var kind = frame[].kind
    var stream = frame[].stream
    var bit = frame[].flags & 1  # END_STREAM or ACK, according to the frame type
    if kind == 1:
        var event = Event(1, stream)
        swap(event.fields, ctx[].fields)
        ctx[].events.append(event^)
    if kind <= 1 and bit:
        ctx[].events.append(Event(2, stream))
    elif kind == 4 and not bit:
        ctx[].events.append(Event(4, stream))
    elif kind == 6 and bit:
        var event = Event(5, stream)
        var payload = frame.unsafe_offset(1).unsafe_bitcast[UInt8]().unsafe_origin_cast[ImmUnsafeAnyOrigin]()
        event.data.extend(Span[UInt8, ImmUnsafeAnyOrigin](unsafe_ptr=payload, length=8))
        ctx[].events.append(event^)
    elif kind == 7:
        ref go = frame.unsafe_bitcast[Goaway]()[]
        var event = Event(6, go.last, go.code)
        if go.length:
            var data = _Buffer(unsafe_from_address=go.opaque)
            event.data.extend(Span[UInt8, ImmUnsafeAnyOrigin](unsafe_ptr=data, length=go.length))
        ctx[].events.append(event^)
    return 0


def _closed(session: Int, stream: Int32, code: UInt32, ctx: _Ctx) abi(.c) -> Int32:
    ctx[].discard(stream)
    ctx[].events.append(Event(3, stream, code))
    return 0


def _sent(session: Int, frame: _Frame, ctx: _Ctx) abi(.c) -> Int32:
    if frame[].kind == 1:
        ctx[].events.append(Event(7, frame[].stream))
    elif frame[].kind == 7:
        var code = frame.unsafe_bitcast[Goaway]()[].code
        ctx[].events.append(Event(UInt32(8 if code else 9), 0, code))
    return 0


def _unsent(session: Int, frame: _Frame, reason: Int32, ctx: _Ctx) abi(.c) -> Int32:
    if frame[].kind == 1:
        ctx[].events.append(Event(3, frame[].stream, 7))  # REFUSED_STREAM
    return 0


comptime Out = Pointer[UInt8, MutUnsafeUntrackedOrigin]
comptime Flags = Pointer[UInt32, MutUnsafeUntrackedOrigin]
comptime Read = def(Int, Int32, Out, Int, Flags, Int, _Ctx) thin abi(.c) -> Int


def _read(
    session: Int, stream: Int32, output: Out, size: Int,
    flags: Flags, source: Int, ctx: _Ctx
) abi(.c) -> Int:
    try:
        var item = ctx[].bodies[stream]
        ref body = item[]
        var count = min(size, len(body.bytes) - body.offset)
        if count > 0:
            unsafe_memcpy(dest=output, src=body.bytes.unsafe_ptr().unsafe_offset(body.offset), count=count)
            body.offset += count
        if body.offset == len(body.bytes):
            flags[] |= 1  # NGHTTP2_DATA_FLAG_EOF
            ctx[].discard(stream)
            ctx[].events.append(Event(10, stream))
        return count
    except:
        return -902  # NGHTTP2_ERR_CALLBACK_FAILURE


@fieldwise_init
struct Provider(Movable):
    var source: Int
    var read: Read


def provider() -> Provider:
    return Provider(0, _read)


def install(lib: OwnedDLHandle, callbacks: Int) raises:
    var begin = lib.get_function[NoneType]("nghttp2_session_callbacks_set_on_begin_headers_callback")
    var header = lib.get_function[NoneType]("nghttp2_session_callbacks_set_on_header_callback")
    var data = lib.get_function[NoneType]("nghttp2_session_callbacks_set_on_data_chunk_recv_callback")
    var receive = lib.get_function[NoneType]("nghttp2_session_callbacks_set_on_frame_recv_callback")
    var close = lib.get_function[NoneType]("nghttp2_session_callbacks_set_on_stream_close_callback")
    var sent = lib.get_function[NoneType]("nghttp2_session_callbacks_set_on_frame_send_callback")
    var unsent = lib.get_function[NoneType]("nghttp2_session_callbacks_set_on_frame_not_send_callback")
    begin(callbacks, _begin)
    header(callbacks, _header)
    data(callbacks, _data)
    receive(callbacks, _receive)
    close(callbacks, _closed)
    sent(callbacks, _sent)
    unsent(callbacks, _unsent)
