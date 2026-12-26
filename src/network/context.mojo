from std.ffi import OwnedDLHandle
from std.memory import ArcPointer
from ..system.openssl import OpenSSL, clear_errors, symbol, take_error
from .selection import Hooks, install
from ..text.cstring import copied

comptime Release = def(Int) thin abi(.c) -> NoneType
comptime Get = def(Int) thin abi(.c) -> Int
comptime Control = def(Int, Int32, Int, Int) thin abi(.c) -> Int
comptime _OPTIONS = UInt64(1 << 17 | 1 << 30)  # NO_COMPRESSION | NO_RENEGOTIATION
comptime _TLS12 = Int32(0x303)
comptime _TLS13 = Int32(0x304)


@fieldwise_init
struct Policy(ImplicitlyCopyable):
    var server: Bool
    var request: Bool
    var strict: Bool
    var minimum: Int32
    var maximum: Int32

    def require_versions(self) raises:
        if self.maximum < self.minimum:
            raise Error("ERR_TLS_INVALID_PROTOCOL_VERSION: Require TLS 1.2 or TLS 1.3")

    def verify(self) -> Int32:
        if self.server:
            if not self.request:
                return 0
            return Int32(3 if self.strict else 1)
        return Int32(1 if self.strict else 0)


def _no_start_line(code: UInt64) -> Bool:
    return code >> 23 == 9 and (code & 0x7fffff) == 108


# These calls run only while the session or its context still owns both libraries.
struct Context(Movable):
    var library: OpenSSL
    var free: Release
    var control: Control
    var store: Get
    var pointer: Int
    var policy: Policy
    var names: List[UInt8]
    var session_policy: List[UInt8]
    var hooks: Optional[ArcPointer[Hooks]]

    def __init__(out self, policy: Policy) raises:
        self.library = OpenSSL()
        self.policy = policy
        self.names = List[UInt8]()
        self.session_policy = List[UInt8]()
        if policy.server:
            self.session_policy.append(UInt8(1 if policy.request else 0))
            self.session_policy.append(UInt8(1 if policy.strict else 0))
        self.hooks = None
        clear_errors(self.library.crypto())
        ref ssl = self.library.tls()
        self.free = symbol[Release](ssl, "SSL_CTX_free")
        self.control = symbol[Control](ssl, "SSL_CTX_ctrl")
        self.store = symbol[Get](ssl, "SSL_CTX_get_cert_store")
        var method = ssl.get_function[Int]("TLS_method")
        var create = ssl.get_function[Int]("SSL_CTX_new")
        self.pointer = create(method())
        if not self.pointer:
            raise Error("ERR_TLS_CONTEXT: SSL_CTX_new")

    def __deinit__(deinit self):
        self._release()

    def _release(self):
        if self.pointer:
            self.free(self.pointer)

    def check(mut self, ok: Bool, name: StaticString) raises:
        if not ok:
            var code = take_error(self.library.crypto())
            if code >> 23 == 20 and (code & 0x7fffff) == 185:  # SSL_R_NO_CIPHER_MATCH
                raise Error("ERR_SSL_NO_CIPHER_MATCH: No cipher match")
            if code >> 23 == 11 and (code & 0x7fffff) == 116:
                raise Error("ERR_OSSL_X509_KEY_VALUES_MISMATCH: Key values mismatch")
            if _no_start_line(code):
                raise Error("ERR_OSSL_PEM_NO_START_LINE: Invalid PEM text")
            var reason = self.library.crypto().get_function[Int]("ERR_reason_error_string")
            var text = reason(code)
            if text:
                raise Error(String("ERR_TLS_CONTEXT: ", name, ": ", copied(text)))
            raise Error(String("ERR_TLS_CONTEXT: ", name, " (", code, ")"))

    def add_authority(mut self, cert: Int) raises:
        if not self.session_policy:
            raise Error("ERR_TLS_INVALID_STATE: Server context already in use")
        var encode = self.library.crypto().get_function[Int32]("i2d_X509")
        var count = Int(encode(cert, Int(0)))
        if count <= 0:
            self.check(False, "i2d_X509")
            return
        var offset = len(self.session_policy)
        self.session_policy.resize(offset + count, 0)
        var output = self.session_policy.unsafe_ptr().unsafe_offset(offset)
        var size = encode(cert, Pointer(to=output))
        self.check(Int(size) == count, "i2d_X509")

    def for_session(mut self) raises -> Int:
        # Both SSL_new and SSL_set_SSL_CTX inherit the context id before lookup.
        if self.session_policy:
            var hash = self.library.crypto().get_function[Int]("SHA256")
            var id = Array[UInt8, 32](fill=0)
            var done = hash(self.session_policy.unsafe_ptr(), UInt(len(self.session_policy)), id.unsafe_ptr())
            self.check(done != 0, "SHA256")
            var set = self.library.tls().get_function[Int32]("SSL_CTX_set_session_id_context")
            var ok = set(self.pointer, id.unsafe_ptr(), UInt32(len(id)))
            self.check(ok == 1, "SSL_CTX_set_session_id_context")
            self.session_policy = List[UInt8]()
        return self.pointer

    def setup(mut self) raises:
        self.check(self.control(self.pointer, 123, Int(self.policy.minimum), 0) == 1, "minVersion")
        self.check(self.control(self.pointer, 124, Int(self.policy.maximum), 0) == 1, "maxVersion")
        _ = self.control(self.pointer, 33, 2, 0)  # SSL_MODE_ACCEPT_MOVING_WRITE_BUFFER
        var options = self.library.tls().get_function[UInt64]("SSL_CTX_set_options")
        var flags = options(self.pointer, _OPTIONS)
        self.check((flags & _OPTIONS) == _OPTIONS, "SSL_CTX_set_options")
        if self.policy.server:
            self.hooks = install(self.library.tls(), self.pointer)


@fieldwise_init
struct NativeContext(ImplicitlyCopyable, Identifiable):
    var state: ArcPointer[Context]

    def __is__(self, other: Self) -> Bool:
        return self.state is other.state


def tlsContext(
    server: Bool, request: Bool, strict: Bool, minimum: Int32, maximum: Int32
) raises -> NativeContext:
    if minimum < 0x301 or minimum > _TLS13 or maximum < 0x301 or maximum > _TLS13:
        raise Error("ERR_TLS_INVALID_PROTOCOL_VERSION: Unrecognized TLS version")
    var context = Context(Policy(server, request, strict, max(_TLS12, minimum), maximum))
    context.setup()
    return NativeContext(ArcPointer(context^))


def contextSystem(context: NativeContext) raises:
    ref state = context.state[]
    clear_errors(state.library.crypto())
    var defaults = state.library.tls().get_function[Int32]("SSL_CTX_set_default_verify_paths")
    var ok = defaults(state.pointer)
    state.check(ok == 1, "SSL_CTX_set_default_verify_paths")


def validate_alpn(names: List[UInt8]) raises:
    var at = 0
    while at < len(names):
        var size = Int(names[at])
        if size == 0 or size > len(names) - at - 1:
            raise Error("ERR_INVALID_ARG_VALUE: Invalid ALPN list")
        at += size + 1
    if at > 65535:
        raise Error("ERR_OUT_OF_RANGE: ALPN list")


def contextAlpn(context: NativeContext, var names: List[UInt8]) raises:
    validate_alpn(names)
    context.state[].names = names^


def _input(lib: OwnedDLHandle, bytes: Span[UInt8, _]) raises -> Int:
    if len(bytes) == 0:
        raise Error("ERR_OSSL_PEM_NO_START_LINE: Empty credential")
    if len(bytes) > 2147483647:
        raise Error("ERR_OUT_OF_RANGE: TLS credential size")
    var create = lib.get_function[Int]("BIO_new_mem_buf")
    var bio = create(bytes.unsafe_ptr(), Int32(len(bytes)))
    if not bio:
        raise Error("ERR_TLS_CONTEXT: BIO_new_mem_buf")
    return bio


# An added chain certificate transfers to SSL_CTX. The leaf and trust store
# take their own reference, so the local reference is always released.
def _certificate(mut state: Context, cert: Int, authority: Bool, leaf: Bool) raises -> Bool:
    if authority:
        if state.policy.server:
            state.add_authority(cert)
        var add = state.library.crypto().get_function[Int32]("X509_STORE_add_cert")
        var ok = add(state.store(state.pointer), cert)
        state.check(ok == 1, "X509_STORE_add_cert")
        if state.policy.server:
            var client = state.library.tls().get_function[Int32]("SSL_CTX_add_client_CA")
            var added = client(state.pointer, cert)
            state.check(added == 1, "SSL_CTX_add_client_CA")
        return False
    if leaf:
        var use = state.library.tls().get_function[Int32]("SSL_CTX_use_certificate")
        var ok = use(state.pointer, cert)
        state.check(ok == 1, "SSL_CTX_use_certificate")
        return False
    state.check(state.control(state.pointer, 14, 0, cert) == 1, "SSL_CTX_add_extra_chain_cert")
    return True


def contextCertificates(context: NativeContext, text: String, authority: Bool) raises:
    ref state = context.state[]
    ref lib = state.library.crypto()
    var drop_bio = symbol[def(Int) thin abi(.c) -> Int32](lib, "BIO_free")
    var drop_cert = symbol[Release](lib, "X509_free")
    var read = symbol[def(Int, Int, Int, Int) thin abi(.c) -> Int](lib, "PEM_read_bio_X509_AUX")
    clear_errors(lib)
    var bio = _input(lib, text.as_bytes())
    try:
        var first = True
        while True:
            var cert = read(bio, 0, 0, 0)
            if not cert:
                var code = take_error(state.library.crypto())
                if not first and _no_start_line(code):
                    return
                if _no_start_line(code):
                    raise Error("ERR_OSSL_PEM_NO_START_LINE: Invalid certificate")
                raise Error(String("ERR_TLS_CERTIFICATE: PEM read failed (", code, ")"))
            var transferred = False
            try:
                transferred = _certificate(state, cert, authority, first)
            finally:
                if not transferred:
                    drop_cert(cert)
            first = False
    finally:
        _ = drop_bio(bio)


def _use_key(mut state: Context, key: Int) raises:
    var leaf = state.library.tls().get_function[Int]("SSL_CTX_get0_certificate")
    var supplied = leaf(state.pointer) != 0
    var use = state.library.tls().get_function[Int32]("SSL_CTX_use_PrivateKey")
    var ok = use(state.pointer, key)
    state.check(ok == 1, "SSL_CTX_use_PrivateKey")
    if not supplied:
        return
    var check = state.library.tls().get_function[Int32]("SSL_CTX_check_private_key")
    var valid = check(state.pointer)
    state.check(valid == 1, "SSL_CTX_check_private_key")


def _passphrase(text: String) raises -> String:
    if "\0" in text:
        raise Error("ERR_INVALID_ARG_VALUE: NUL in passphrase")
    return text + "\0"


def contextKey(context: NativeContext, text: String, passphrase: String) raises:
    ref state = context.state[]
    var password = _passphrase(passphrase)
    ref lib = state.library.crypto()
    var drop = symbol[Release](lib, "EVP_PKEY_free")
    var drop_bio = symbol[def(Int) thin abi(.c) -> Int32](lib, "BIO_free")
    var read = lib.get_function[Int]("PEM_read_bio_PrivateKey")
    clear_errors(lib)
    var bio = _input(lib, text.as_bytes())
    try:
        var key = read(bio, Int(0), Int(0), password.as_bytes().unsafe_ptr())
        state.check(key != 0, "PEM_read_bio_PrivateKey")
        try:
            _use_key(state, key)
        finally:
            drop(key)
    finally:
        _ = drop_bio(bio)


def contextTickets(context: NativeContext) raises -> List[UInt8]:
    ref state = context.state[]
    clear_errors(state.library.crypto())
    var length = state.control(state.pointer, 58, 0, 0)
    state.check(length > 0, "ticket size")
    var bytes = List[UInt8](length=length, fill=0)
    var ok = state.control(state.pointer, 58, length, Int(bytes.unsafe_ptr()))
    state.check(ok == 1, "ticket keys")
    return bytes^


def setContextTickets(context: NativeContext, bytes: Span[UInt8, _]) raises:
    ref state = context.state[]
    clear_errors(state.library.crypto())
    var length = state.control(state.pointer, 58, 0, 0)
    state.check(length > 0, "ticket size")
    if len(bytes) != length:
        raise Error(String("ERR_INVALID_ARG_VALUE: Expected ", length, " bytes for ticket keys"))
    var ok = state.control(state.pointer, 59, length, Int(bytes.unsafe_ptr()))
    state.check(ok == 1, "ticket keys")


@fieldwise_init
struct _Bundle(Movable):
    var key: Int
    var cert: Int
    var chain: Int


def _install(mut state: Context, bundle: _Bundle) raises:
    if bundle.cert:
        _ = _certificate(state, bundle.cert, False, True)
    if bundle.key:
        _use_key(state, bundle.key)
    if bundle.chain:
        var pop = symbol[Get](state.library.crypto(), "OPENSSL_sk_shift")
        var drop = symbol[Release](state.library.crypto(), "X509_free")
        var cert = pop(bundle.chain)
        while cert:
            try:
                _ = _certificate(state, cert, False, False)
            except error:
                drop(cert)
                raise error^
            cert = pop(bundle.chain)


def contextPfx(context: NativeContext, data: Span[UInt8, _], passphrase: String) raises:
    ref state = context.state[]
    var password = _passphrase(passphrase)
    ref crypto = state.library.crypto()
    var drop = symbol[Release](crypto, "PKCS12_free")
    var drop_key = symbol[Release](crypto, "EVP_PKEY_free")
    var drop_cert = symbol[Release](crypto, "X509_free")
    var drop_bio = symbol[def(Int) thin abi(.c) -> Int32](crypto, "BIO_free")
    var drop_chain = symbol[def(Int, Release) thin abi(.c) -> NoneType](crypto, "OPENSSL_sk_pop_free")
    var read = crypto.get_function[Int]("d2i_PKCS12_bio")
    var parse = crypto.get_function[Int32]("PKCS12_parse")
    clear_errors(crypto)
    var bio = _input(crypto, data)
    var container = read(bio, Int(0))
    _ = drop_bio(bio)
    if not container:
        state.check(False, "d2i_PKCS12_bio")
        return
    var bundle = _Bundle(0, 0, 0)
    var status = parse(container, password.as_bytes().unsafe_ptr(), Pointer(to=bundle.key),
                       Pointer(to=bundle.cert), Pointer(to=bundle.chain))
    drop(container)
    try:
        state.check(status == 1, "PKCS12_parse")
        _install(state, bundle)
    finally:
        if bundle.chain:
            drop_chain(bundle.chain, drop_cert)
        if bundle.key:
            drop_key(bundle.key)
        if bundle.cert:
            drop_cert(bundle.cert)


def _terminated(value: String) raises -> String:
    if "\0" in value:
        raise Error("ERR_INVALID_ARG_VALUE: NUL in TLS configuration")
    return value + "\0"


def _configure(mut state: Context, key: Int32, list: String) raises:
    var ok = state.control(state.pointer, key, 0, Int(list.as_bytes().unsafe_ptr()))
    state.check(ok == 1, "TLS algorithm list")


def configure_suites(mut state: Context, suites: String) raises:
    var names = _terminated(suites)
    var select = state.library.tls().get_function[Int32]("SSL_CTX_set_ciphersuites")
    var ok = select(state.pointer, names.as_bytes().unsafe_ptr())
    state.check(ok == 1, "SSL_CTX_set_ciphersuites")


def contextAlgorithms(
    context: NativeContext, ciphers: String, suites: String, sigalgs: String, groups: String
) raises:
    ref state = context.state[]
    clear_errors(state.library.crypto())
    if suites:
        configure_suites(state, suites)
        if not ciphers:
            state.policy.minimum = _TLS13
            state.check(state.control(state.pointer, 123, Int(_TLS13), 0) == 1, "minVersion")
    if ciphers:
        var list = _terminated(ciphers)
        var set = state.library.tls().get_function[Int32]("SSL_CTX_set_cipher_list")
        var ok = set(state.pointer, list.as_bytes().unsafe_ptr())
        state.check(ok == 1, "ciphers")
    if sigalgs:
        _configure(state, 98, _terminated(sigalgs))
    if groups and groups != "auto":
        _configure(state, 92, _terminated(groups))
