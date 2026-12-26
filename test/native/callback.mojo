import tsonic_native.node_mojo.http2.engine as engine
from tsonic_native.node_mojo.system.libraries import CARES, NGHTTP2
from std.ffi import OwnedDLHandle, RTLD
comptime Raw = Pointer[NoneType, MutUnsafeUntrackedOrigin]

def got(ctx: Raw, status: Int32, timeouts: Int32, host: Int) abi(.c):
    var at = ctx.unsafe_bitcast[Int]()
    at[] = 1 if status == 0 and timeouts == 0 and host != 0 else -1

def send(session: Raw, data: Raw, length: Int, flags: Int32, ctx: Raw) abi(.c) -> Int:
    var at = ctx.unsafe_bitcast[Int]()
    try:
        if at[] < 0:
            raise Error("forced")
        at[] += length
        return length
    except:
        at[] = -2
        return -902

def dns() raises:
    var lib = OwnedDLHandle(CARES, RTLD.NOW | RTLD.NODELETE)
    var init = lib.get_function[Int32]("ares_library_init")
    var make = lib.get_function[Int32]("ares_init")
    var query = lib.get_function[NoneType]("ares_gethostbyname")
    var end = lib.get_function[NoneType]("ares_destroy")
    var cleanup = lib.get_function[NoneType]("ares_library_cleanup")
    var channel: Int = 0
    var status: Int = 0
    if init(Int32(3)) != 0:
        raise Error("ares_library_init")
    if make(Pointer(to=channel)) != 0:
        cleanup()
        raise Error("ares_init")
    query(channel, "127.0.0.1\0".as_bytes().unsafe_ptr(), Int32(2), got, Pointer(to=status))
    end(channel)
    cleanup()
    if status != 1: raise Error("bad DNS callback")

def h2(start: Int) raises:
    var lib = OwnedDLHandle(NGHTTP2, RTLD.NOW | RTLD.NODELETE)
    var init = lib.get_function[Int32]("nghttp2_session_callbacks_new")
    var store = lib.get_function[NoneType]("nghttp2_session_callbacks_set_send_callback2")
    var make = lib.get_function[Int32]("nghttp2_session_client_new")
    var submit = lib.get_function[Int32]("nghttp2_submit_settings")
    var write = lib.get_function[Int32]("nghttp2_session_send")
    var end = lib.get_function[NoneType]("nghttp2_session_del")
    var cleanup = lib.get_function[NoneType]("nghttp2_session_callbacks_del")
    var context: Int = start
    var callbacks: Int = 0
    var session: Int = 0
    if init(Pointer(to=callbacks)) != 0: raise Error("nghttp2 init")
    store(callbacks, send)
    var made = make(Pointer(to=session), callbacks, Pointer(to=context))
    cleanup(callbacks)
    if made != 0: raise Error("nghttp2 create")
    if submit(session, UInt8(0), Int(0), Int(0)) != 0:
        end(session)
        raise Error("nghttp2 submit")
    var status = write(session)
    end(session)
    if start < 0:
        if context != -2 or status != -902: raise Error("failure escaped")
    elif context != 33 or status != 0:
        raise Error("missing data")

def transfer(src: engine.NativeSession, dst: engine.NativeSession) raises -> Int:
    var count = 0
    while True:
        var bytes = engine.nativeOutput(src)
        if not bytes:
            break
        engine.nativeFeed(dst, Span(bytes))
        count += len(bytes)
    return count


def consume(peer: engine.NativeSession, stream: UInt32) raises -> Int:
    var count = 0
    while True:
        var event = engine.nativeNext(peer)
        if not event:
            break
        if engine.eventKind(event.value()) == 0:
            var bytes = engine.eventBytes(event.value())
            for byte in bytes:
                if byte != 123:
                    raise Error("data corrupt")
            count += len(bytes)
    engine.nativeConsume(peer, stream, UInt32(count))
    return count


def large(src: engine.NativeSession, dst: engine.NativeSession, stream: UInt32) raises:
    var body = List[UInt8](length=160000, fill=123)
    engine.nativeData(src, stream, body^, True)
    _ = transfer(src, dst)
    if transfer(src, dst) != 0:
        raise Error("window exceeded")
    var count = consume(dst, stream)
    if count != 65535:
        raise Error(String("unexpected initial window ", count))
    for i in range(4):
        if count == 160000:
            return
        _ = transfer(dst, src)
        _ = transfer(src, dst)
        count += consume(dst, stream)
    raise Error("flow control did not resume")


def peer() raises:
    var server = engine.nativeSession(True, 100, 65535)
    var client = engine.nativeSession(False, 100, 65535)
    var settings = List[UInt32]()
    engine.nativeSubmit(server, Span(settings))
    engine.nativeSubmit(client, Span(settings))
    _ = transfer(client, server)
    _ = transfer(server, client)
    var request: List[String] = [":method", "POST", ":scheme", "http", ":path", "/", ":authority", "localhost"]
    var stream = engine.nativeHeaders(client, -1, Span(request), False, False)
    _ = transfer(client, server)
    large(client, server, stream)
    var response: List[String] = [":status", "200"]
    _ = engine.nativeHeaders(server, Int32(stream), Span(response), False, False)
    _ = transfer(server, client)
    large(server, client, stream)


def malformed() raises:
    var server = engine.nativeSession(True, 100, 65535)
    var invalid = String("GET / HTTP/1.1\\r\\nHost: localhost\\r\\n\\r\\n")
    try:
        engine.nativeFeed(server, invalid.as_bytes())
    except:
        return
    raise Error("invalid HTTP/2 preface accepted")


def main() raises:
    print("== own")
    dns()
    h2(0)
    h2(-1)
    malformed()
    peer()
