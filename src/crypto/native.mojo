# Digests by libcrypto of OpenSSL 3, random values by the kernel.
from std.ffi import external_call
from .functions import digest

from ..text.bytes import hexadecimal
from ..system.errors import EINTR, errno, failure, terminated
from std.memory import ArcPointer
from tsonic_runtime.loop import Loop
from tsonic_runtime.task import Pending, Work
from ..buffer import encodeText
from ..string_decoder import NativeDecoder
from ..system.openssl import OpenSSL, DigestCalls
from .algorithms import names
from .kdf import Scrypt, Settings
from .state import HashHandle, HmacHandle, CipherHandle, DecipherHandle, SignHandle, VerifyHandle, KeyObjectHandle
from .hash import Hash, Hmac
from .transform import Transform
from .signing import Signing, sign, verify
from .keys import Generation, load_key, public_key, secret_key, wrong_key
from .derivation import agreement


struct CryptoState(Defaultable, Movable):
    var calls: Optional[ArcPointer[DigestCalls]]
    var random: List[UInt8]
    var next: Int

    def __init__(out self):
        self.calls = None
        self.random = List[UInt8]()
        self.next = 0

    def digests(mut self) raises -> ArcPointer[DigestCalls]:
        if not self.calls:
            self.calls = ArcPointer(DigestCalls())
        return self.calls.value()


def decode(text: String, encoding: String) raises -> List[UInt8]:
    if encoding == "hex" and len(text.as_bytes()) % 2:
        raise Error("ERR_INVALID_ARG_VALUE: Odd number of hexadecimal digits")
    return encodeText(text, encoding)


def encode(data: Span[UInt8, _], encoding: String) -> String:
    if encoding == "hex":
        return hexadecimal(data)
    var decoder = NativeDecoder(encoding)
    return decoder.read(data, True)


def createHashNative(mut state: CryptoState, algorithm: String) raises -> HashHandle:
    return HashHandle(ArcPointer(Hash(state.digests(), algorithm)))


def hashUpdateNative(handle: HashHandle, data: Span[UInt8, _]) raises:
    handle.state[].update(data)


def hashUpdateTextNative(handle: HashHandle, data: String, encoding: String) raises:
    var bytes = decode(data, encoding)
    handle.state[].update(Span(bytes))


def hashDigestNative(handle: HashHandle) raises -> List[UInt8]:
    return handle.state[].finish()


def hashDigestTextNative(handle: HashHandle, encoding: String) raises -> String:
    var bytes = handle.state[].finish()
    return encode(Span(bytes), encoding)


def hashCopyNative(handle: HashHandle) raises -> HashHandle:
    return HashHandle(ArcPointer(handle.state[].duplicate()))


def createHmacNative(mut state: CryptoState, algorithm: String, key: Span[UInt8, _]) raises -> HmacHandle:
    return HmacHandle(ArcPointer(Hmac(state.digests(), algorithm, key)))


def hmacUpdateNative(handle: HmacHandle, data: Span[UInt8, _]) raises:
    handle.state[].update(data)


def hmacUpdateTextNative(handle: HmacHandle, data: String, encoding: String) raises:
    var bytes = decode(data, encoding)
    handle.state[].update(Span(bytes))


def hmacDigestNative(handle: HmacHandle) raises -> List[UInt8]:
    return handle.state[].finish()


def hmacDigestTextNative(handle: HmacHandle, encoding: String) raises -> String:
    var bytes = handle.state[].finish()
    return encode(Span(bytes), encoding)


def cipher(algorithm: String, key: Span[UInt8, _], iv: Span[UInt8, _]) raises -> CipherHandle:
    return CipherHandle(ArcPointer(Transform(algorithm, key, iv, True)))


def cipherUpdateDataNative(handle: CipherHandle, data: Span[UInt8, _]) raises -> List[UInt8]:
    return handle.state[].update(data)


def cipherUpdateTextNative(handle: CipherHandle, data: String) raises -> List[UInt8]:
    return handle.state[].update(data.as_bytes())


def cipherUpdateTextEncodingNative(handle: CipherHandle, data: String, encoding: String) raises -> List[UInt8]:
    var bytes = decode(data, encoding)
    return handle.state[].update(Span(bytes))


def cipherFinalNative(handle: CipherHandle) raises -> List[UInt8]:
    return handle.state[].finish()


def cipherFinalTextNative(handle: CipherHandle, encoding: String) raises -> String:
    var bytes = handle.state[].finish()
    return encode(Span(bytes), encoding)


def cipherSetAADNative(handle: CipherHandle, data: Span[UInt8, _]) raises:
    handle.state[].aad(data)


def cipherGetAuthTagNative(handle: CipherHandle) raises -> List[UInt8]:
    return handle.state[].tag()


def cipherSetAutoPaddingNative(handle: CipherHandle, enabled: Bool) raises:
    handle.state[].padding(enabled)


def decipher(algorithm: String, key: Span[UInt8, _], iv: Span[UInt8, _]) raises -> DecipherHandle:
    return DecipherHandle(ArcPointer(Transform(algorithm, key, iv, False)))


def decipherUpdateDataNative(handle: DecipherHandle, data: Span[UInt8, _]) raises -> List[UInt8]:
    return handle.state[].update(data)


def decipherUpdateTextNative(handle: DecipherHandle, data: String) raises -> List[UInt8]:
    return handle.state[].update(data.as_bytes())


def decipherUpdateTextEncodingNative(handle: DecipherHandle, data: String, encoding: String) raises -> List[UInt8]:
    var bytes = decode(data, encoding)
    return handle.state[].update(Span(bytes))


def decipherFinalNative(handle: DecipherHandle) raises -> List[UInt8]:
    return handle.state[].finish()


def decipherFinalTextNative(handle: DecipherHandle, encoding: String) raises -> String:
    var bytes = handle.state[].finish()
    return encode(Span(bytes), encoding)


def decipherSetAADNative(handle: DecipherHandle, data: Span[UInt8, _]) raises:
    handle.state[].aad(data)


def decipherSetAuthTagNative(handle: DecipherHandle, tag: Span[UInt8, _]) raises:
    handle.state[].authenticate(tag)


def decipherSetAutoPaddingNative(handle: DecipherHandle, enabled: Bool) raises:
    handle.state[].padding(enabled)


def digestBytes(algorithm: String, data: Span[UInt8, _]) raises -> String:
    _ = terminated(algorithm)
    var owner = OpenSSL()
    var result = digest(owner.crypto(), algorithm, data)
    return hexadecimal(Span(result))


def digestText(algorithm: String, data: String) raises -> String:
    return digestBytes(algorithm, data.as_bytes())


def fill_random(to: Span[mut=True, UInt8, _]) raises:
    var done = 0
    while done < len(to):
        var found = external_call["getrandom", Int](to.unsafe_ptr().unsafe_offset(done), len(to) - done, UInt32(0))
        if found > 0:
            done += found
        else:
            var code = errno()
            if code != EINTR:
                raise failure("getrandom", code)


def randomList(count: UInt32) raises -> List[UInt8]:
    var result = List[UInt8]()
    result.resize(unsafe_uninit_length=Int(count))
    fill_random(Span(result))
    return result^


def uuidText(mut state: CryptoState) raises -> String:
    if state.next == len(state.random):
        state.random = randomList(128 * 16)
        state.next = 0
    var begin = state.next
    state.next += 16
    var bytes = Span(state.random)[begin:state.next]
    bytes[6] = (bytes[6] & 0x0F) | 0x40
    bytes[8] = (bytes[8] & 0x3F) | 0x80
    var digits = "0123456789abcdef".as_bytes()
    var result = String(unsafe_uninit_length=36)
    var to = result.unsafe_ptr_mut()
    comptime for i in range(16):
        comptime gaps = Int(i >= 4) + Int(i >= 6) + Int(i >= 8) + Int(i >= 10)
        comptime at = i * 2 + gaps
        comptime if i == 4 or i == 6 or i == 8 or i == 10:
            to.unsafe_offset(at - 1)[] = UInt8(ord("-"))
        to.unsafe_offset(at)[] = digits[Int(bytes[i] >> 4)]
        to.unsafe_offset(at + 1)[] = digits[Int(bytes[i] & 15)]
    return result^


def bounded(minimum: UInt32, maximum: UInt32) raises -> UInt32:
    if minimum >= maximum:
        raise Error("ERR_OUT_OF_RANGE: max must exceed min")
    var width = UInt64(maximum) - UInt64(minimum)
    var total = UInt64(1) << 32
    var limit = total - total % width
    var bytes = Array[UInt8, 4](fill=0)
    while True:
        fill_random(Span(bytes))
        var n = UInt64(0)
        for i in range(4):
            n = (n << 8) | UInt64(bytes[i])
        if n < limit:
            return minimum + UInt32(n % width)


def nodeGetCiphers() raises -> List[String]:
    return names(False)


def nodeGetHashes() raises -> List[String]:
    return names(True)


def nodeRandomInt(minimum: UInt32, maximum: UInt32) raises -> UInt32:
    return bounded(minimum, maximum)


def nodeTimingSafeEqual(a: Span[UInt8, _], b: Span[UInt8, _]) raises -> Bool:
    if len(a) != len(b):
        raise Error("ERR_CRYPTO_TIMING_SAFE_EQUAL_LENGTH: Inputs must have the same byte length")
    var library = OpenSSL()
    var compare = library.crypto().get_function[Int32]("CRYPTO_memcmp")
    return compare(a.unsafe_ptr(), b.unsafe_ptr(), len(a)) == 0


def randomFillSyncNative(buffer: MutSpan[UInt8, _]) raises:
    fill_random(buffer)


@fieldwise_init
struct _Fill(Work):
    comptime Result = List[UInt8]
    var data: List[UInt8]

    def run(deinit self) raises -> List[UInt8]:
        var data = self.data^
        fill_random(Span(data))
        return data^


def randomFillNative(mut loop: Loop, var buffer: List[UInt8]) -> Pending[List[UInt8]]:
    return loop.work(_Fill(buffer^))


struct Cost(Movable):
    var value: Scrypt

    def __init__(out self, n: Optional[UInt32], r: Optional[UInt32], p: Optional[UInt32], maximum: Optional[UInt32]):
        self.value = Scrypt(n, r, p, maximum)

    def take(deinit self) -> Scrypt:
        return self.value^


@fieldwise_init
struct _Derive(Work):
    comptime Result = List[UInt8]
    var settings: Settings
    var a: List[UInt8]
    var b: List[UInt8]
    var info: List[UInt8]

    def run(deinit self) raises -> List[UInt8]:
        return self.settings.result(Span(self.a), Span(self.b), Span(self.info))


def pbkdf2SyncNative(password: Span[UInt8, _], salt: Span[UInt8, _], iterations: UInt32, keylen: UInt32, digest: String) raises -> List[UInt8]:
    var settings = Settings.pbkdf(iterations, keylen, digest)
    var empty = List[UInt8]()
    return settings.result(password, salt, Span(empty))


def pbkdf2Native(mut loop: Loop, var password: List[UInt8], var salt: List[UInt8], iterations: UInt32, keylen: UInt32, digest: String) -> Pending[List[UInt8]]:
    var settings = Settings.pbkdf(iterations, keylen, digest)
    return loop.work(_Derive(settings^, password^, salt^, []))


def scryptBytes(password: Span[UInt8, _], salt: Span[UInt8, _], keylen: UInt32, var cost: Cost) raises -> List[UInt8]:
    var settings = Settings.scrypt(keylen, cost^.take())
    var empty = List[UInt8]()
    return settings.result(password, salt, Span(empty))


def scryptJob(mut loop: Loop, var password: List[UInt8], var salt: List[UInt8], keylen: UInt32, var cost: Cost) -> Pending[List[UInt8]]:
    var settings = Settings.scrypt(keylen, cost^.take())
    return loop.work(_Derive(settings^, password^, salt^, []))


def hkdfSyncNative(digest: String, key: Span[UInt8, _], salt: Span[UInt8, _], info: Span[UInt8, _], length: UInt32) raises -> List[UInt8]:
    var settings = Settings.hkdf(digest, length)
    return settings.result(key, salt, info)


def hkdfNative(mut loop: Loop, digest: String, var key: List[UInt8], var salt: List[UInt8], var info: List[UInt8], length: UInt32) -> Pending[List[UInt8]]:
    var settings = Settings.hkdf(digest, length)
    return loop.work(_Derive(settings^, key^, salt^, info^))


def createSignNative(mut state: CryptoState, algorithm: String) raises -> SignHandle:
    return SignHandle(ArcPointer(Signing(state.digests(), algorithm)))


def signUpdateDataNative(handle: SignHandle, data: Span[UInt8, _]) raises:
    handle.state[].update(data)


def signUpdateTextNative(handle: SignHandle, data: String, encoding: String) raises:
    var bytes = decode(data, encoding)
    handle.state[].update(Span(bytes))


def signBytesWithKey(handle: SignHandle, pem: Span[UInt8, _]) raises -> List[UInt8]:
    return handle.state[].sign(pem)


def signTextWithKey(handle: SignHandle, pem: Span[UInt8, _], encoding: String) raises -> String:
    var signature = handle.state[].sign(pem)
    return encode(Span(signature), encoding)


def createVerifyNative(mut state: CryptoState, algorithm: String) raises -> VerifyHandle:
    return VerifyHandle(ArcPointer(Signing(state.digests(), algorithm)))


def verifyUpdateDataNative(handle: VerifyHandle, data: Span[UInt8, _]) raises:
    handle.state[].update(data)


def verifyUpdateTextNative(handle: VerifyHandle, data: String, encoding: String) raises:
    var bytes = decode(data, encoding)
    handle.state[].update(Span(bytes))


def verifyBytesWithKey(handle: VerifyHandle, pem: Span[UInt8, _], signature: Span[UInt8, _]) raises -> Bool:
    return handle.state[].verify(pem, signature)


def verifyTextWithKey(handle: VerifyHandle, pem: Span[UInt8, _], signature: String, encoding: String) raises -> Bool:
    var bytes = decode(signature, encoding)
    return handle.state[].verify(pem, Span(bytes))


def createPrivateKeyNative(pem: String) raises -> KeyObjectHandle:
    return KeyObjectHandle(load_key(pem.as_bytes(), True))


def createPublicKeyPemNative(pem: String) raises -> KeyObjectHandle:
    return KeyObjectHandle(load_key(pem.as_bytes(), False))


def createPublicKeyFromKeyNative(key: KeyObjectHandle) raises -> KeyObjectHandle:
    return KeyObjectHandle(public_key(key.value))


def createSecretKeyNative(data: Span[UInt8, _]) raises -> KeyObjectHandle:
    return KeyObjectHandle(secret_key(data))


def diffieHellmanNative(private_key: KeyObjectHandle, peer: KeyObjectHandle) raises -> List[UInt8]:
    if private_key.value.key[].info.kind != "private" or peer.value.key[].info.kind != "public":
        raise wrong_key()
    var owner = OpenSSL()
    var result = agreement(owner.crypto(), private_key.value, peer.value)
    var data = result.data^
    result.data = []
    return data^


def keyObjectTypeNative(handle: KeyObjectHandle) -> String:
    return handle.value.key[].info.kind


def keyObjectAsymmetricTypeNative(handle: KeyObjectHandle) -> Optional[String]:
    if handle.value.key[].secret:
        return None
    return handle.value.key[].info.name.copy()


def keyObjectSymmetricKeySizeNative(handle: KeyObjectHandle) -> Optional[UInt32]:
    if handle.value.key[].secret:
        return UInt32(len(handle.value.key[].secret.value().data))
    return None


def signDataKeyNative(mut state: CryptoState, var algorithm: Optional[String], data: Span[UInt8, _], key: KeyObjectHandle) raises -> List[UInt8]:
    return sign(state.digests(), algorithm, data, key.value)


def verifyDataKeyNative(
    mut state: CryptoState, var algorithm: Optional[String], data: Span[UInt8, _], key: KeyObjectHandle, signature: Span[UInt8, _]
) raises -> Bool:
    return verify(state.digests(), algorithm, data, key.value, signature)


@fieldwise_init
struct Pair(Movable):
    var keys: Tuple[String, String]

    def publicPem(self) -> String:
        return self.keys[0]

    def privatePem(self) -> String:
        return self.keys[1]


@fieldwise_init
struct _Generate(Work):
    comptime Result = Pair
    var operation: Generation

    def run(deinit self) raises -> Pair:
        return Pair(self.operation.generate())


def pair(kind: String, modulus: Optional[UInt32], var curve: Optional[String]) raises -> Pair:
    var operation = Generation(kind, modulus, curve^)
    return Pair(operation.generate())


def pairTask(mut loop: Loop, kind: String, modulus: Optional[UInt32], var curve: Optional[String]) -> Pending[Pair]:
    return loop.work(_Generate(Generation(kind, modulus, curve^)))
