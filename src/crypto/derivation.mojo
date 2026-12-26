from std.ffi import OwnedDLHandle
from ..system.openssl import clear_errors, take_error
from .pkey import address, require_pointer
from .handles import NativeCryptoKey
from .material import Secret, invalid, require_success


def _hkdf_input(lib: OwnedDLHandle, ctx: Int, name: String, data: Span[UInt8, _]) raises:
    var supply = lib.get_function[Int32](name)
    clear_errors(lib)
    require_success(lib, supply(ctx, data.unsafe_ptr(), Int32(len(data))), "Invalid HKDF parameter")


@fieldwise_init
struct Derivation(Movable):
    var md: Int

    def pbkdf(
        self, lib: OwnedDLHandle, data: Span[UInt8, _], salt: Span[UInt8, _],
        iterations: Int32, mut output: List[UInt8]
    ) raises:
        var derive = lib.get_function[Int32]("PKCS5_PBKDF2_HMAC")
        clear_errors(lib)
        var code = derive(data.unsafe_ptr(), Int32(len(data)), salt.unsafe_ptr(), Int32(len(salt)),
                          iterations, self.md, Int32(len(output)), output.unsafe_ptr())
        require_success(lib, code, "PBKDF2 failed")

    def hkdf(
        self, lib: OwnedDLHandle, key: Span[UInt8, _], salt: Span[UInt8, _],
        info: Span[UInt8, _], mut output: List[UInt8]
    ) raises:
        var context = lib.get_function[Int]("EVP_PKEY_CTX_new_from_name")
        var close = lib.get_function[NoneType]("EVP_PKEY_CTX_free")
        var start = lib.get_function[Int32]("EVP_PKEY_derive_init")
        var set_md = lib.get_function[Int32]("EVP_PKEY_CTX_set_hkdf_md")
        var derive = lib.get_function[Int32]("EVP_PKEY_derive")
        var label = String("HKDF\0")
        clear_errors(lib)
        var ctx = context(Int(0), label.as_bytes().unsafe_ptr(), Int(0))
        if ctx == 0:
            _ = take_error(lib)
            raise invalid("HKDF initialization")
        try:
            clear_errors(lib)
            require_success(lib, start(ctx), "HKDF initialization")
            clear_errors(lib)
            require_success(lib, set_md(ctx, self.md), "HKDF digest")
            _hkdf_input(lib, ctx, "EVP_PKEY_CTX_set1_hkdf_key", key)
            _hkdf_input(lib, ctx, "EVP_PKEY_CTX_set1_hkdf_salt", salt)
            _hkdf_input(lib, ctx, "EVP_PKEY_CTX_add1_hkdf_info", info)
            var size = UInt(len(output))
            clear_errors(lib)
            require_success(lib, derive(ctx, output.unsafe_ptr(), Pointer(to=size)), "HKDF failed")
            if size != UInt(len(output)):
                raise invalid("Wrong HKDF output length")
        finally:
            close(ctx)


def agreement(lib: OwnedDLHandle, key: NativeCryptoKey, peer: NativeCryptoKey) raises -> Secret:
    var context = lib.get_function[Int]("EVP_PKEY_CTX_new")
    var close = lib.get_function[NoneType]("EVP_PKEY_CTX_free")
    var start = lib.get_function[Int32]("EVP_PKEY_derive_init")
    var connect = lib.get_function[Int32]("EVP_PKEY_derive_set_peer")
    var agree = lib.get_function[Int32]("EVP_PKEY_derive")
    clear_errors(lib)
    var ctx = require_pointer(lib, context(address(key), Int(0)), "Agreement context")
    try:
        clear_errors(lib)
        require_success(lib, start(ctx), "Agreement setup")
        clear_errors(lib)
        require_success(lib, connect(ctx, address(peer)), "Wrong peer key")
        var length = UInt(0)
        clear_errors(lib)
        require_success(lib, agree(ctx, Int(0), Pointer(to=length)), "Agreement size")
        var shared = Secret(List[UInt8](length=Int(length), fill=0))
        clear_errors(lib)
        require_success(lib, agree(ctx, shared.data.unsafe_ptr(), Pointer(to=length)), "Agreement failed")
        shared.data.shrink(Int(length))
        return shared^
    finally:
        close(ctx)
