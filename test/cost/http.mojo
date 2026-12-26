from std.ffi import external_call
from std.os import abort


def finish(request: Int, base: Int) abi(.c):
    _ = request
    _ = external_call["event_base_loopbreak", Int32](base)


def respond(request: Int, base: Int) abi(.c):
    var address = external_call["evhttp_request_get_uri", Int](request)
    var body = external_call["evbuffer_new", Int]()
    if not address or not body:
        abort()
    var uri = Pointer[UInt8, ImmUnsafeAnyOrigin](unsafe_from_address=address)
    var size = external_call["strlen", Int](uri)
    var path = String(from_utf8_lossy=Span[UInt8, ImmUnsafeAnyOrigin](unsafe_ptr=uri, length=size))
    if path == "/stop":
        external_call["evhttp_request_set_on_complete_cb", NoneType](request, finish, base)
        if external_call["evbuffer_add", Int32](body, "ok".as_bytes().unsafe_ptr(), Int(2)):
            abort()
    elif path == "/small" or path == "/large":
        var data = List[UInt8](length=32 if path == "/small" else 8388608, fill=65)
        if external_call["evbuffer_add", Int32](body, data.unsafe_ptr(), len(data)):
            abort()
    else:
        abort()
    external_call["evhttp_send_reply", NoneType](request, Int32(200), "OK\0".as_bytes().unsafe_ptr(), body)
    external_call["evbuffer_free", NoneType](body)


def main() raises:
    var base = external_call["event_base_new", Int]()
    if not base:
        raise Error("event loop")
    var server = external_call["evhttp_new", Int](base)
    if not server:
        raise Error("HTTP server")
    external_call["evhttp_set_gencb", NoneType](server, respond, base)
    var handle = external_call["evhttp_bind_socket_with_handle", Int](
        server, "127.0.0.1\0".as_bytes().unsafe_ptr(), UInt16(0)
    )
    if not handle:
        raise Error("listen")
    var fd = external_call["evhttp_bound_socket_get_fd", Int32](handle)
    var address = Array[UInt8, 16](fill=0)
    var size = UInt32(16)
    if external_call["getsockname", Int32](fd, address.unsafe_ptr(), Pointer(to=size)):
        raise Error("address")
    print(Int(address[2]) * 256 + Int(address[3]))
    _ = external_call["fflush", Int32](Int(0))
    var done = external_call["event_base_dispatch", Int32](base)
    external_call["evhttp_free", NoneType](server)
    external_call["event_base_free", NoneType](base)
    if done:
        raise Error("loop")
