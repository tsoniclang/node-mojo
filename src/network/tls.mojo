from std.memory import ArcPointer
from .context import Control, Get, NativeContext, Release, _OPTIONS, validate_alpn
from ..system.openssl import OpenSSL, clear_errors, symbol, take_error
from .selection import Hello
from .socket import received

comptime _Call = def(Int) thin abi(.c) -> Int32
comptime _Error = def(Int, Int32) thin abi(.c) -> Int32
comptime _Count = Pointer[Int, MutUnsafeAnyOrigin]
comptime _Transfer = def(Int, Int, Int, _Count) thin abi(.c) -> Int32


struct _Calls(Movable):
    var free: Release
    var handshake: _Call
    var shutdown: _Call
    var shutdown_flags: _Call
    var buffered: _Call
    var classify: _Error
    var read: _Transfer
    var write: _Transfer
    var take: _Transfer
    var feed: _Transfer
    var pending: Get
    var control: Control
    var verify: Get
    var peer: Get

    def __init__(out self, mut library: OpenSSL) raises:
        ref ssl = library.tls()
        self.free = symbol[Release](ssl, "SSL_free")
        self.handshake = symbol[_Call](ssl, "SSL_do_handshake")
        self.shutdown = symbol[_Call](ssl, "SSL_shutdown")
        self.shutdown_flags = symbol[_Call](ssl, "SSL_get_shutdown")
        self.buffered = symbol[_Call](ssl, "SSL_has_pending")
        self.classify = symbol[_Error](ssl, "SSL_get_error")
        self.read = symbol[_Transfer](ssl, "SSL_read_ex")
        self.write = symbol[_Transfer](ssl, "SSL_write_ex")
        self.verify = symbol[Get](ssl, "SSL_get_verify_result")
        self.peer = symbol[Get](ssl, "SSL_get0_peer_certificate")
        ref crypto = library.crypto()
        self.take = symbol[_Transfer](crypto, "BIO_read_ex")
        self.feed = symbol[_Transfer](crypto, "BIO_write_ex")
        self.pending = symbol[Get](crypto, "BIO_ctrl_pending")
        self.control = symbol[Control](crypto, "BIO_ctrl")


def _identity(code: Int) -> String:
    if code == 9:
        return "CERT_NOT_YET_VALID"
    if code == 10:
        return "CERT_HAS_EXPIRED"
    if code == 18:
        return "DEPTH_ZERO_SELF_SIGNED_CERT"
    if code == 19:
        return "SELF_SIGNED_CERT_IN_CHAIN"
    if code == 20:
        return "UNABLE_TO_GET_ISSUER_CERT_LOCALLY"
    if code == 21:
        return "UNABLE_TO_VERIFY_LEAF_SIGNATURE"
    if code == 62 or code == 64:
        return "ERR_TLS_CERT_ALTNAME_INVALID"
    return String("ERR_TLS_CERTIFICATE_", code)


struct Session(Movable):
    var initial: NativeContext
    var active: NativeContext
    var hello: ArcPointer[Hello]
    var api: _Calls
    var ssl: Int
    var input: Int
    var output: Int
    var status: Int32
    var identity: String
    var numeric: Bool
    var started: Bool
    var mismatch: Bool
    var finished: Bool
    var failed: Bool

    def __init__(out self, context: NativeContext, pause: Bool) raises:
        self.initial = context
        self.active = context
        self.hello = ArcPointer(Hello(pause, context.state[].names))
        self.api = _Calls(context.state[].library)
        self.ssl = 0
        self.input = 0
        self.output = 0
        self.status = 0
        self.identity = ""
        self.numeric = False
        self.started = False
        self.mismatch = False
        self.finished = False
        self.failed = False

    def __deinit__(deinit self):
        self._close()

    def _close(self):
        if self.ssl:
            self.api.free(self.ssl)

    def begin(mut self) raises:
        if self.failed:
            raise Error("ERR_TLS_INVALID_STATE: Failed TLS session")
        self.status = 0
        clear_errors(self.initial.state[].library.crypto())

    def application(mut self) raises:
        if not self.finished:
            raise Error("ERR_TLS_INVALID_STATE: TLS handshake incomplete")
        self.begin()

    def classify(mut self, result: Int32) raises:
        # This must be the very next OpenSSL call on this thread.
        self.status = self.api.classify(self.ssl, result)
        if self.status == 2 or self.status == 3 or self.status == 6 or self.status == 11:
            return
        self.failed = True
        var code = take_error(self.initial.state[].library.crypto())
        var verification = self.api.verify(self.ssl)
        if verification and self.active.state[].policy.strict:
            raise Error(_identity(verification) + ": TLS peer verification failed")
        if (code & 0x7fffff) == 294 or self.status == 5:
            raise Error("ECONNRESET: Connection ended without close_notify")
        raise Error(String("ERR_TLS_PROTOCOL: OpenSSL error ", code))

    def create(mut self) raises:
        self.begin()
        ref context = self.initial.state[]
        var make = context.library.tls().get_function[Int]("SSL_new")
        self.ssl = make(context.pointer)
        context.check(self.ssl != 0, "SSL_new")
        var attach = symbol[def(Int, Int, Int) thin abi(.c) -> NoneType](context.library.tls(), "SSL_set_bio")
        ref crypto = context.library.crypto()
        var release = crypto.get_function[Int32]("BIO_free")
        var memory = crypto.get_function[Int]("BIO_s_mem")
        var create = crypto.get_function[Int]("BIO_new")
        var method = memory()
        self.input = create(method)
        if not self.input:
            raise Error("ERR_TLS_CONTEXT: SSL input BIO")
        self.output = create(method)
        if not self.output:
            _ = release(self.input)
            raise Error("ERR_TLS_CONTEXT: SSL output BIO")
        attach(self.ssl, self.input, self.output)
        ref ssl = context.library.tls()
        if context.policy.server:
            var record = ssl.get_function[Int32]("SSL_set_ex_data")
            if record(self.ssl, Int32(0), Pointer(to=self.hello[])) != 1:
                raise Error("ERR_TLS_CONTEXT: SSL_set_ex_data")
            var accept = ssl.get_function[NoneType]("SSL_set_accept_state")
            accept(self.ssl)
        else:
            var connect = ssl.get_function[NoneType]("SSL_set_connect_state")
            connect(self.ssl)
            if context.names:
                var protocols = ssl.get_function[Int32]("SSL_set_alpn_protos")
                if protocols(self.ssl, context.names.unsafe_ptr(), UInt32(len(context.names))) != 0:
                    raise Error("ERR_TLS_CONTEXT: ALPN")
        self.policy()

    def policy(mut self) raises:
        ref context = self.active.state[]
        ref tls = context.library.tls()
        var control = tls.get_function[Int]("SSL_ctrl")
        var p = context.policy
        if control(self.ssl, Int32(123), Int(p.minimum), Int(0)) != 1 or \
                control(self.ssl, Int32(124), Int(p.maximum), Int(0)) != 1:
            raise Error("ERR_TLS_CONTEXT: Protocol versions")
        var options = tls.get_function[UInt64]("SSL_set_options")
        if (options(self.ssl, _OPTIONS) & _OPTIONS) != _OPTIONS:
            raise Error("ERR_TLS_CONTEXT: Protocol options")
        if control(self.ssl, Int32(106), Int(1), context.store(context.pointer)) != 1:
            raise Error("ERR_TLS_CONTEXT: Verification trust store")
        var verify = tls.get_function[NoneType]("SSL_set_verify")
        if p.server and p.request and not p.strict:
            verify(self.ssl, p.verify(), _record)
        else:
            verify(self.ssl, p.verify(), _strict)
        if p.server:
            var get = tls.get_function[Int]("SSL_CTX_get_client_CA_list")
            var copy = tls.get_function[Int]("SSL_dup_CA_list")
            var set = tls.get_function[NoneType]("SSL_set_client_CA_list")
            var list = get(context.pointer)
            var names = copy(list) if list else 0
            if list and not names:
                raise Error("ERR_TLS_CONTEXT: Copying client authority list")
            set(self.ssl, names)


def _strict(ok: Int32, store: Int) abi(.c) -> Int32:
    return ok


def _record(ok: Int32, store: Int) abi(.c) -> Int32:
    # In optional client-auth mode OpenSSL retains the verification result.
    return 1


@fieldwise_init
struct NativeSession(ImplicitlyCopyable, Identifiable):
    var state: ArcPointer[Session]

    def __is__(self, other: Self) -> Bool:
        return self.state is other.state


def tlsSession(context: NativeContext, pause: Bool) raises -> NativeSession:
    context.state[].policy.require_versions()
    var session = Session(context, pause)
    session.create()
    return NativeSession(ArcPointer(session^))


def tlsName(session: NativeSession, var identity: String, numeric: Bool, sni: String) raises:
    if session.state[].started or session.state[].initial.state[].policy.server:
        raise Error("ERR_TLS_INVALID_STATE: Cannot set a TLS identity now")
    if not identity or "\0" in identity or "\0" in sni:
        raise Error("ERR_INVALID_ARG_VALUE: Invalid TLS name")
    ref state = session.state[]
    state.begin()
    ref context = state.initial.state[]
    ref ssl = context.library.tls()
    var get = ssl.get_function[Int]("SSL_get0_param")
    var parameters = get(state.ssl)
    if sni:
        var set = ssl.get_function[Int]("SSL_ctrl")
        var name = sni + "\0"
        if set(state.ssl, Int32(55), Int(0), name.as_bytes().unsafe_ptr()) != 1:
            raise Error("ERR_TLS_CONTEXT: SNI")
    ref crypto = context.library.crypto()
    if numeric:
        var ip = crypto.get_function[Int32]("X509_VERIFY_PARAM_set1_ip_asc")
        var address = identity + "\0"
        if ip(parameters, address.as_bytes().unsafe_ptr()) != 1:
            raise Error("ERR_TLS_CONTEXT: Invalid IP address")
    else:
        var host = crypto.get_function[Int32]("X509_VERIFY_PARAM_set1_host")
        if host(parameters, identity.as_bytes().unsafe_ptr(), identity.byte_length()) != 1:
            raise Error("ERR_TLS_CONTEXT: Invalid hostname")
    state.identity = identity^
    state.numeric = numeric


def tlsSelect(session: NativeSession, context: NativeContext, var protocols: List[UInt8], required: Bool) raises:
    ref state = session.state[]
    if state.status != 11 or not context.state[].policy.server:
        raise Error("ERR_TLS_INVALID_STATE: No pending ClientHello")
    validate_alpn(protocols)
    state.begin()
    context.state[].policy.require_versions()
    var select = state.initial.state[].library.tls().get_function[Int]("SSL_set_SSL_CTX")
    if select(state.ssl, context.state[].pointer) != context.state[].pointer:
        raise Error("ERR_TLS_CONTEXT: SSL_set_SSL_CTX")
    state.active = context
    state.policy()
    state.hello[].protocols = protocols^ if required else context.state[].names.copy()
    state.hello[].require_match = required


def tlsOfferedName(session: NativeSession) -> String:
    return session.state[].hello[].name.copy()


def tlsOfferedProtocols(session: NativeSession) -> List[UInt8]:
    return session.state[].hello[].offered.copy()


def tlsReject(session: NativeSession):
    session.state[].hello[].rejected = True


def resume_from(session: NativeSession, previous: NativeSession) raises:
    ref state = session.state[]
    ref old = previous.state[]
    if state.started or not old.finished or state.initial.state[].policy.server:
        raise Error("ERR_TLS_INVALID_STATE: Cannot resume session")
    if not (state.initial is old.initial):
        raise Error("ERR_TLS_INVALID_STATE: Session belongs to another client context")
    state.begin()
    ref tls = state.initial.state[].library.tls()
    var get = tls.get_function[Int]("SSL_get_session")
    var set = tls.get_function[Int32]("SSL_set_session")
    var ticket = get(old.ssl)
    if not ticket or set(state.ssl, ticket) != 1:
        raise Error("ERR_TLS_INVALID_STATE: Session unavailable")


def _check_resumed(mut state: Session) raises:
    ref context = state.initial.state[]
    var reused = context.library.tls().get_function[Int32]("SSL_session_reused")
    if not reused(state.ssl):
        return
    var result = state.api.verify(state.ssl)
    if result != 0 and context.policy.strict:
        state.failed = True
        raise Error(_identity(result) + ": The resumed peer did not pass verification")
    var peer = state.api.peer(state.ssl)
    if not peer:
        state.mismatch = True
    elif state.numeric:
        var ip = context.library.crypto().get_function[Int32]("X509_check_ip_asc")
        var address = state.identity + "\0"
        state.mismatch = ip(peer, address.as_bytes().unsafe_ptr(), UInt32(0)) != 1
    else:
        var host = context.library.crypto().get_function[Int32]("X509_check_host")
        state.mismatch = host(peer, state.identity.as_bytes().unsafe_ptr(), state.identity.byte_length(),
                              UInt32(0), Int(0)) != 1
    if state.mismatch and context.policy.strict:
        state.failed = True
        raise Error("ERR_TLS_CERT_ALTNAME_INVALID: Resumed session has a different identity")


def tlsHandshake(session: NativeSession) raises -> Bool:
    ref state = session.state[]
    var policy = state.initial.state[].policy
    if not policy.server and policy.strict and not state.identity:
        raise Error("ERR_TLS_INVALID_STATE: A verified TLS client needs a peer identity")
    state.started = True
    state.begin()
    var result = state.api.handshake(state.ssl)
    if result != 1:
        state.classify(result)
        return False
    if not policy.server:
        if state.identity:
            _check_resumed(state)
        else:
            state.mismatch = True
    state.finished = True
    return True


def tlsStatus(session: NativeSession) -> Int32:
    return session.state[].status


def tlsRead(session: NativeSession, size: UInt32) raises -> Optional[List[UInt8]]:
    ref state = session.state[]
    state.application()
    var limit = min(16384, Int(size))
    if limit == 0:
        raise Error("ERR_OUT_OF_RANGE: TLS read size must be positive")
    var data = List[UInt8](capacity=limit)
    data.resize(unsafe_uninit_length=limit)
    var read = 0
    var result = state.api.read(state.ssl, Int(data.unsafe_ptr()), limit,
                                Pointer(to=read).unsafe_origin_cast[MutUnsafeAnyOrigin]())
    if result != 1:
        state.classify(result)
        if state.status != 6:
            return None
    return received(data, read)


def tlsWrite(session: NativeSession, data: Span[UInt8, _], offset: UInt32) raises -> UInt32:
    ref state = session.state[]
    state.application()
    if Int(offset) >= len(data):
        raise Error("ERR_OUT_OF_RANGE: Empty TLS write")
    var part = data[Int(offset):]
    var count = min(16384, len(part))
    var written = 0
    var result = state.api.write(state.ssl, Int(part.unsafe_ptr()), count,
                                 Pointer(to=written).unsafe_origin_cast[MutUnsafeAnyOrigin]())
    if result != 1:
        state.classify(result)
        return 0
    return UInt32(written)


def tlsTake(session: NativeSession) raises -> List[UInt8]:
    ref state = session.state[]
    var count = state.api.pending(state.output)
    var data = List[UInt8](capacity=count)
    if count:
        data.resize(unsafe_uninit_length=count)
        var got = 0
        if state.api.take(state.output, Int(data.unsafe_ptr()), count,
                          Pointer(to=got).unsafe_origin_cast[MutUnsafeAnyOrigin]()) != 1 or got != count:
            raise Error("ERR_TLS_PROTOCOL: Cannot drain output BIO")
    return data^


def tlsFeed(session: NativeSession, bytes: Span[UInt8, _]) raises:
    ref state = session.state[]
    if not bytes:
        _ = state.api.control(state.input, 130, 0, 0)  # EOF after remaining bytes
        return
    var written = 0
    if state.api.feed(state.input, Int(bytes.unsafe_ptr()), len(bytes),
                      Pointer(to=written).unsafe_origin_cast[MutUnsafeAnyOrigin]()) != 1 or written != len(bytes):
        raise Error("ERR_TLS_PROTOCOL: Cannot feed input BIO")


def tlsShutdown(session: NativeSession) raises -> Bool:
    ref state = session.state[]
    state.application()
    var result = state.api.shutdown(state.ssl)
    if result == 0:
        state.status = 2
    elif result < 0:
        state.classify(result)
    return result == 1


def tlsIdle(session: NativeSession) -> Bool:
    ref state = session.state[]
    return (
        state.finished and not state.failed
        and not state.api.shutdown_flags(state.ssl)
        and not state.api.buffered(state.ssl)
        and not state.api.pending(state.input)
        and not state.api.pending(state.output)
    )


def tlsAuthorized(session: NativeSession) -> Bool:
    ref state = session.state[]
    return state.finished and not state.mismatch and state.api.peer(state.ssl) != 0 and state.api.verify(state.ssl) == 0


def tlsAuthorizationError(session: NativeSession) -> String:
    ref state = session.state[]
    if state.mismatch:
        return "ERR_TLS_CERT_ALTNAME_INVALID"
    if not state.api.peer(state.ssl):
        return "PEER_DID_NOT_RETURN_A_CERTIFICATE"
    var code = state.api.verify(state.ssl)
    return _identity(code) if code else String()


def tlsAlpn(session: NativeSession) raises -> String:
    ref state = session.state[]
    var get = state.active.state[].library.tls().get_function[NoneType]("SSL_get0_alpn_selected")
    var address = 0
    var count = UInt32(0)
    get(state.ssl, Pointer(to=address), Pointer(to=count))
    if not count:
        return ""
    var raw = Pointer[UInt8, ImmUnsafeAnyOrigin](unsafe_from_address=address)
    return String(from_utf8_lossy=Span[UInt8, ImmUnsafeAnyOrigin](unsafe_ptr=raw, length=Int(count)))
