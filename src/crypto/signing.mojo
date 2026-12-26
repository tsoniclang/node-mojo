from std.memory import ArcPointer
from ..system.openssl import DigestCalls
from ..system.openssl import clear_errors
from .algorithms import digest_type
from .functions import sign_value, verify_value
from .handles import NativeCryptoKey
from .hash import DigestState
from .keys import load_key, wrong_key
from .material import require_success
from .pkey import address


struct Signing(Movable):
    var digest: DigestState

    def __init__(out self, var calls: ArcPointer[DigestCalls], algorithm: String) raises:
        var state = DigestState(calls^)
        state.start(algorithm)
        self.digest = state^

    def update(mut self, data: Span[UInt8, _]) raises:
        if not self.digest.context:
            raise Error("ERR_CRYPTO_INVALID_STATE: No active signature operation")
        self.digest.update(data)

    def sign(mut self, pem: Span[UInt8, _]) raises -> List[UInt8]:
        var key = load_key(pem, True)
        return self._sign(key)

    def _sign(mut self, key: NativeCryptoKey) raises -> List[UInt8]:
        var ctx = self.digest.active()
        try:
            ref lib = self.digest.calls[].library
            var size = lib.get_function[Int32]("EVP_PKEY_get_size")
            var write = lib.get_function[Int32]("EVP_SignFinal")
            var limit = size(address(key))
            if limit <= 0:
                raise wrong_key()
            var signature = List[UInt8](unsafe_uninit_length=Int(limit))
            var length = UInt32(0)
            clear_errors(lib)
            var status = write(ctx, signature.unsafe_ptr(), Pointer(to=length), address(key))
            require_success(lib, status, "Signing failed")
            signature.shrink(Int(length))
            return signature^
        finally:
            self.digest.close()

    def verify(mut self, pem: Span[UInt8, _], signature: Span[UInt8, _]) raises -> Bool:
        var key = load_key(pem, False)
        return self._verify(key, signature)

    def _verify(mut self, key: NativeCryptoKey, signature: Span[UInt8, _]) raises -> Bool:
        var ctx = self.digest.active()
        try:
            ref lib = self.digest.calls[].library
            var check = lib.get_function[Int32]("EVP_VerifyFinal")
            clear_errors(lib)
            var status = check(ctx, signature.unsafe_ptr(), UInt32(len(signature)), address(key))
            if status != 1:
                clear_errors(lib)
            return status == 1
        finally:
            self.digest.close()


def initialize(mut state: DigestState, algorithm: Optional[String], key: NativeCryptoKey, signing: Bool) raises:
    ref kind = key.key[].info.kind
    if kind == "secret" or (signing and kind != "private"):
        raise wrong_key()
    ref lib = state.calls[].library
    var md = digest_type(lib, state.calls[].names, algorithm.value()) if algorithm else 0
    var name = String("EVP_DigestSignInit" if signing else "EVP_DigestVerifyInit")
    var begin = lib.get_function[Int32](name)
    clear_errors(lib)
    require_success(lib, begin(state.context, Int(0), md, Int(0), address(key)), "Signature setup")


def sign(var calls: ArcPointer[DigestCalls], algorithm: Optional[String], data: Span[UInt8, _], key: NativeCryptoKey) raises -> List[UInt8]:
    var state = DigestState(calls^)
    initialize(state, algorithm, key, True)
    return sign_value(state.calls[].library, state.context, data)


def verify(
    var calls: ArcPointer[DigestCalls], algorithm: Optional[String], data: Span[UInt8, _], key: NativeCryptoKey, signature: Span[UInt8, _]
) raises -> Bool:
    var state = DigestState(calls^)
    initialize(state, algorithm, key, False)
    return verify_value(state.calls[].library, state.context, signature, data)
