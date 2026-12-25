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
    var lib = OwnedDLHandle("libcares.so.2", RTLD.NOW | RTLD.NODELETE)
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
    var lib = OwnedDLHandle("libnghttp2.so.14", RTLD.NOW | RTLD.NODELETE)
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

def main() raises:
    print("== own")
    dns()
    h2(0)
    h2(-1)
