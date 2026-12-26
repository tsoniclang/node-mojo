from std.ffi import OwnedDLHandle
from std.memory import ArcPointer
from ..system.openssl import clear_errors, take_error
from .handles import NativeCryptoKey
from .material import Details, Key, PKey, invalid, require_success


def family(details: Details) -> String:
    if details.name == "ECDH" or details.name == "ECDSA":
        return "EC"
    if details.name == "RSA-PSS" or details.name == "RSA-OAEP":
        return "RSA"
    return details.name


def group(details: Details) raises -> String:
    var curve = details.curve.value()
    if curve == "P-256":
        return "prime256v1"
    if curve == "P-384":
        return "secp384r1"
    if curve == "P-521":
        return "secp521r1"
    raise invalid("Unsupported curve")


def field_size(details: Details) -> Int:
    var curve = details.curve.value()
    return 32 if curve == "P-256" else 48 if curve == "P-384" else 66


def address(key: NativeCryptoKey) -> Int:
    return key.key[].asymmetric.value().address


def require_pointer(lib: OwnedDLHandle, value: Int, message: String) raises -> Int:
    if value == 0:
        _ = take_error(lib)
        raise invalid(message)
    return value


def from_bytes(lib: OwnedDLHandle, values: Span[UInt8, _]) raises -> Int:
    var read = lib.get_function[Int]("BN_bin2bn")
    clear_errors(lib)
    return require_pointer(lib, read(values.unsafe_ptr(), Int32(len(values)), Int(0)), "Invalid key integer")


def integer_bytes(lib: OwnedDLHandle, number: Int, width: Int = 0) raises -> List[UInt8]:
    var count = lib.get_function[Int32]("BN_num_bits")
    var export = lib.get_function[Int32]("BN_bn2binpad")
    clear_errors(lib)
    var size = width if width else (Int(count(number)) + 7) // 8
    var result = List[UInt8](length=size, fill=0)
    clear_errors(lib)
    if export(number, result.unsafe_ptr(), Int32(size)) != Int32(size):
        _ = take_error(lib)
        raise invalid("Key integer length")
    return result^


def component(lib: OwnedDLHandle, key: Int, name: String, width: Int = 0) raises -> List[UInt8]:
    var get = lib.get_function[Int32]("EVP_PKEY_get_bn_param")
    var release = lib.get_function[NoneType]("BN_clear_free")
    var number = 0
    var label = name + "\0"
    clear_errors(lib)
    require_success(lib, get(key, label.as_bytes().unsafe_ptr(), Pointer(to=number)), "Missing key field")
    try:
        return integer_bytes(lib, number, width)
    finally:
        release(number)


def _check_group(lib: OwnedDLHandle, key: Int, details: Details) raises:
    var read = lib.get_function[Int32]("EVP_PKEY_get_group_name")
    var text = String()
    text.resize(80)
    var count = UInt(0)
    clear_errors(lib)
    require_success(lib, read(key, text.unsafe_ptr_mut(), Int(80), Pointer(to=count)), "Missing curve")
    text.resize(Int(count))
    if text != group(details):
        raise invalid("Wrong curve")


def validate_import(mut key: PKey, details: Details) raises:
    if family(details) != "RSA" and family(details) != "EC":
        return
    ref lib = key.owner.crypto()
    var create = lib.get_function[Int]("EVP_PKEY_CTX_new")
    var free = lib.get_function[NoneType]("EVP_PKEY_CTX_free")
    var public = lib.get_function[Int32]("EVP_PKEY_public_check")
    var pair = lib.get_function[Int32]("EVP_PKEY_pairwise_check")
    clear_errors(lib)
    var ctx = require_pointer(lib, create(key.address, Int(0)), "Key check")
    try:
        clear_errors(lib)
        require_success(lib, public(ctx), "Invalid public key")
        if details.kind == "private":
            clear_errors(lib)
            require_success(lib, pair(ctx), "Inconsistent key components")
    finally:
        free(ctx)


def accept(var key: PKey, var details: Details) raises -> NativeCryptoKey:
    ref lib = key.owner.crypto()
    var test = lib.get_function[Int32]("EVP_PKEY_is_a")
    var label = family(details) + "\0"
    clear_errors(lib)
    require_success(lib, test(key.address, label.as_bytes().unsafe_ptr()), "Wrong key algorithm")
    if family(details) == "RSA":
        var measure = lib.get_function[Int32]("EVP_PKEY_get_bits")
        clear_errors(lib)
        details.modulus = measure(key.address)
        details.exponent = component(lib, key.address, "e")
    elif family(details) == "EC":
        _check_group(lib, key.address, details)
    return NativeCryptoKey(ArcPointer(Key(details^, key^)))


def encode_der(lib: OwnedDLHandle, name: String, address: Int) raises -> List[UInt8]:
    var write = lib.get_function[Int32](name)
    clear_errors(lib)
    var size = write(address, Int(0))
    if size <= 0:
        _ = take_error(lib)
        raise invalid("Key encoding failed")
    var output = List[UInt8](length=Int(size), fill=0)
    var at = output.unsafe_ptr()
    clear_errors(lib)
    if write(address, Pointer(to=at)) != size:
        _ = take_error(lib)
        raise invalid("Key encoding failed")
    return output^


def decode_der(lib: OwnedDLHandle, name: String, data: List[UInt8]) raises -> Int:
    var read = lib.get_function[Int](name)
    var pos = data.unsafe_ptr()
    clear_errors(lib)
    var value = read(Int(0), Pointer(to=pos), len(data))
    return require_pointer(lib, value, "Invalid key data")


def to_spki(lib: OwnedDLHandle, key: Int) raises -> List[UInt8]:
    return encode_der(lib, "i2d_PUBKEY", key)


def to_pkcs8(lib: OwnedDLHandle, key: Int) raises -> List[UInt8]:
    var convert = lib.get_function[Int]("EVP_PKEY2PKCS8")
    var release = lib.get_function[NoneType]("PKCS8_PRIV_KEY_INFO_free")
    clear_errors(lib)
    var record = require_pointer(lib, convert(key), "Private key encoding")
    try:
        return encode_der(lib, "i2d_PKCS8_PRIV_KEY_INFO", record)
    finally:
        release(record)


def from_der(lib: OwnedDLHandle, data: List[UInt8], private: Bool) raises -> Int:
    if not private:
        return decode_der(lib, "d2i_PUBKEY", data)
    var convert = lib.get_function[Int]("EVP_PKCS82PKEY")
    var release = lib.get_function[NoneType]("PKCS8_PRIV_KEY_INFO_free")
    var record = decode_der(lib, "d2i_PKCS8_PRIV_KEY_INFO", data)
    try:
        clear_errors(lib)
        return require_pointer(lib, convert(record), "Private key decoding")
    finally:
        release(record)


def context(lib: OwnedDLHandle, name: String) raises -> Int:
    var create = lib.get_function[Int]("EVP_PKEY_CTX_new_from_name")
    var label = name + "\0"
    clear_errors(lib)
    return require_pointer(lib, create(Int(0), label.as_bytes().unsafe_ptr(), Int(0)), "Key context")


def _set_rsa(lib: OwnedDLHandle, ctx: Int, bits: Int32, exponent: List[UInt8]) raises:
    var set_bits = lib.get_function[Int32]("EVP_PKEY_CTX_set_rsa_keygen_bits")
    var set_exp = lib.get_function[Int32]("EVP_PKEY_CTX_set1_rsa_keygen_pubexp")
    var release = lib.get_function[NoneType]("BN_clear_free")
    clear_errors(lib)
    require_success(lib, set_bits(ctx, bits), "Invalid RSA modulus length")
    var number = from_bytes(lib, Span(exponent))
    try:
        clear_errors(lib)
        require_success(lib, set_exp(ctx, number), "Invalid RSA public exponent")
    finally:
        release(number)


def generate(lib: OwnedDLHandle, details: Details, bits: Int32, exponent: List[UInt8]) raises -> Int:
    var kind = family(details)
    var curve = group(details) if kind == "EC" else String()
    return generate_key(lib, kind, curve, bits, exponent)


def generate_key(lib: OwnedDLHandle, kind: String, name: String, bits: Int32, exponent: List[UInt8]) raises -> Int:
    var start = lib.get_function[Int32]("EVP_PKEY_keygen_init")
    var create = lib.get_function[Int32]("EVP_PKEY_keygen")
    var release = lib.get_function[NoneType]("EVP_PKEY_CTX_free")
    var ctx = context(lib, kind)
    try:
        clear_errors(lib)
        require_success(lib, start(ctx), "Key generation")
        if kind == "RSA":
            _set_rsa(lib, ctx, bits, exponent)
        elif kind == "EC":
            var set = lib.get_function[Int32]("EVP_PKEY_CTX_set_group_name")
            var curve = name + "\0"
            clear_errors(lib)
            require_success(lib, set(ctx, curve.as_bytes().unsafe_ptr()), "Unsupported curve")
        var key = 0
        clear_errors(lib)
        require_success(lib, create(ctx, Pointer(to=key)), "Key generation")
        return key
    finally:
        release(ctx)
