from std.ffi import OwnedDLHandle
from std.memory import ArcPointer
from ..system.openssl import clear_errors, take_error
from ..system.errors import terminated
from ..text.cstring import copied
from .handles import NativeCryptoKey
from .material import Details, Key, PKey, Secret, require_success
from .pkey import address, generate_key, require_pointer, to_spki, from_der


def wrong_key() -> Error:
    return Error("ERR_CRYPTO_INVALID_KEY_OBJECT_TYPE: Incompatible key")


def _wrap(var material: PKey, private: Bool) raises -> NativeCryptoKey:
    ref lib = material.owner.crypto()
    var name = lib.get_function[Int]("EVP_PKEY_get0_type_name")
    var label = copied(require_pointer(lib, name(material.address), "Missing key type"))
    var info = Details(label.lower(), None, None, None)
    info.kind = "private" if private else "public"
    return NativeCryptoKey(ArcPointer(Key(info^, material^)))


def secret_key(data: Span[UInt8, _]) raises -> NativeCryptoKey:
    var bytes = List[UInt8]()
    bytes.extend(data)
    var info = Details("", None, None, None)
    info.kind = "secret"
    return NativeCryptoKey(ArcPointer(Key(info^, Secret(bytes^))))


def public_key(key: NativeCryptoKey) raises -> NativeCryptoKey:
    if key.key[].info.kind != "private":
        raise wrong_key()
    var result = PKey()
    ref lib = result.owner.crypto()
    var bytes = to_spki(lib, address(key))
    result.address = from_der(lib, bytes, False)
    return _wrap(result^, False)


def _load(lib: OwnedDLHandle, text: Span[UInt8, _], private: Bool) raises -> Int:
    if not len(text) or len(text) > 2147483647:
        return 0
    var memory = lib.get_function[Int]("BIO_new_mem_buf")
    var close = lib.get_function[Int32]("BIO_free")
    var name = String("PEM_read_bio_PrivateKey" if private else "PEM_read_bio_PUBKEY")
    var read = lib.get_function[Int](name)
    var bio = require_pointer(lib, memory(text.unsafe_ptr(), Int32(len(text))), "PEM input")
    try:
        clear_errors(lib)
        # Explicit empty password prevents an interactive password prompt.
        var empty = UInt8(0)
        var key = read(bio, Int(0), Int(0), Pointer(to=empty))
        if not key:
            _ = take_error(lib)
        return key
    finally:
        _ = close(bio)


def load_key(text: Span[UInt8, _], private: Bool) raises -> NativeCryptoKey:
    var result = PKey()
    ref lib = result.owner.crypto()
    result.address = _load(lib, text, private)
    if result.address:
        return _wrap(result^, private)
    if not private:
        result.address = _load(lib, text, True)
        if result.address:
            var input = _wrap(result^, True)
            return public_key(input)
    raise Error("ERR_OSSL_UNSUPPORTED: Cannot decode PEM key")


def _pem(lib: OwnedDLHandle, key: Int, private: Bool) raises -> String:
    var memory = lib.get_function[Int]("BIO_s_mem")
    var create = lib.get_function[Int]("BIO_new")
    var close = lib.get_function[Int32]("BIO_free")
    var pending = lib.get_function[Int]("BIO_ctrl_pending")
    var read = lib.get_function[Int32]("BIO_read_ex")
    var bio = require_pointer(lib, create(memory()), "PEM output")
    try:
        clear_errors(lib)
        if private:
            var write_key = lib.get_function[Int32]("PEM_write_bio_PKCS8PrivateKey")
            var status = write_key(bio, key, Int(0), Int(0), Int32(0), Int(0), Int(0))
            require_success(lib, status, "Private key export")
        else:
            var write_key = lib.get_function[Int32]("PEM_write_bio_PUBKEY")
            require_success(lib, write_key(bio, key), "Public key export")
        var size = pending(bio)
        var bytes = List[UInt8](unsafe_uninit_length=size)
        var read_count = 0
        require_success(lib, read(bio, bytes.unsafe_ptr(), size, Pointer(to=read_count)), "PEM read")
        if read_count != size:
            raise Error("Incomplete PEM output")
        return String(from_utf8_lossy=bytes)
    finally:
        _ = close(bio)


@fieldwise_init
struct Generation(Movable):
    var kind: String
    var bits: Optional[UInt32]
    var curve: Optional[String]

    def generate(self) raises -> Tuple[String, String]:
        if self.kind == "ec" and not self.curve:
            raise Error("ERR_INVALID_ARG_TYPE: Expected a named curve")
        if self.kind == "rsa" and not self.bits:
            raise Error("ERR_INVALID_ARG_TYPE: Expected a modulus length")
        var name = self.curve.value().copy() if self.curve else String()
        _ = terminated(name)
        var bits = self.bits.value() if self.bits else UInt32(0)
        if bits > 2147483647:
            raise Error("ERR_OUT_OF_RANGE: Invalid modulus length")
        var key = PKey()
        ref lib = key.owner.crypto()
        var kind = self.kind.upper()
        try:
            key.address = generate_key(lib, kind, name, Int32(bits), [1, 0, 1])
        except problem:
            if kind == "RSA" and bits < 512:
                raise Error("ERR_OSSL_KEY_SIZE_TOO_SMALL: Key size too small")
            raise problem^
        return (_pem(lib, key.address, False), _pem(lib, key.address, True))
