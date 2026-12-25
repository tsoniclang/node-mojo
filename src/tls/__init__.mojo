from ..network.context import NativeContext, tlsContext, Get
from ..network.openssl import symbol
from ..network.tls import NativeSession
from ..text.cstring import copied
from .peer import certificate


struct SecureContext(ImplicitlyCopyable, Identifiable):
    var context: NativeContext

    def __init__(out self, var handle: NativeContext):
        self.context = handle^

    def __is__(self, other: Self) -> Bool:
        return self.context is other.context


def prepared(context: SecureContext) -> NativeContext:
    return context.context


def peerCertificate(session: NativeSession) raises -> Optional[List[String]]:
    ref state = session.state[]
    var cert = state.api.peer(state.ssl)
    if not cert:
        return None
    return certificate(state.active.state[].library.crypto(), cert)


def protocol(session: NativeSession) raises -> Optional[String]:
    ref state = session.state[]
    var version = state.active.state[].library.tls().get_function[Int]("SSL_get_version")
    var address = version(state.ssl)
    if not address:
        return None
    return copied(address)


def servername(session: NativeSession) raises -> Optional[String]:
    ref state = session.state[]
    var name = state.active.state[].library.tls().get_function[Int]("SSL_get_servername")
    var address = name(state.ssl, Int32(0))
    if not address:
        return None
    return copied(address)


def cipherName(session: NativeSession) raises -> Optional[String]:
    ref state = session.state[]
    ref tls = state.active.state[].library.tls()
    var current = tls.get_function[Int]("SSL_get_current_cipher")
    var name = tls.get_function[Int]("SSL_CIPHER_get_name")
    var cipher = current(state.ssl)
    if not cipher:
        return None
    return copied(name(cipher))


def nativeCiphers() raises -> List[String]:
    var context = tlsContext(False, False, True, 0x303, 0x304)
    _include_ccm(context)
    return _ciphers(context)


def _include_ccm(context: NativeContext) raises:
    ref state = context.state[]
    var suites = String(
        "TLS_AES_256_GCM_SHA384:TLS_CHACHA20_POLY1305_SHA256:TLS_AES_128_GCM_SHA256:",
        "TLS_AES_128_CCM_SHA256:TLS_AES_128_CCM_8_SHA256\0",
    )
    var select = state.library.tls().get_function[Int32]("SSL_CTX_set_ciphersuites")
    var ok = select(state.pointer, suites.as_bytes().unsafe_ptr())
    state.check(ok == 1, "SSL_CTX_set_ciphersuites")


def _ciphers(context: NativeContext) raises -> List[String]:
    ref state = context.state[]
    var size = symbol[def(Int) thin abi(.c) -> Int32](state.library.crypto(), "OPENSSL_sk_num")
    var entry = symbol[def(Int, Int32) thin abi(.c) -> Int](state.library.crypto(), "OPENSSL_sk_value")
    var names = symbol[Get](state.library.tls(), "SSL_CIPHER_get_name")
    var ciphers = symbol[Get](state.library.tls(), "SSL_CTX_get_ciphers")
    var stack = ciphers(state.pointer)
    var result = List[String]()
    for i in range(Int(size(stack))):
        var name = copied(names(entry(stack, Int32(i)))).lower()
        var position = 0
        while position < len(result) and result[position] < name:
            position += 1
        if position == len(result) or result[position] != name:
            result.insert(position, name^)
    return result^
