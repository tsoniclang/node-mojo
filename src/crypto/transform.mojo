from std.ffi import OwnedDLHandle
from std.os import abort
from ..system.openssl import OpenSSL, clear_errors
from ..system.errors import terminated
from .functions import control, update, finish, IV_LENGTH, GET_TAG, SET_TAG
from .material import require_success
from .pkey import require_pointer


def invalid_state() -> Error:
    return Error("ERR_CRYPTO_INVALID_STATE: Invalid state for this operation")


struct Transform(Movable):
    var owner: OpenSSL
    var ctx: Int
    var encrypt: Bool
    var authenticated: Bool
    var tagged: Bool
    var saved: List[UInt8]

    def __init__(out self, name: String, key: Span[UInt8, _], iv: Span[UInt8, _], encrypt: Bool) raises:
        var library = OpenSSL()
        ref lib = library.crypto()
        var allocate = lib.get_function[Int]("EVP_CIPHER_CTX_new")
        var drop = lib.get_function[NoneType]("EVP_CIPHER_CTX_free")
        var fetch = lib.get_function[Int]("EVP_CIPHER_fetch")
        var release = lib.get_function[NoneType]("EVP_CIPHER_free")
        var label = terminated(name)
        clear_errors(lib)
        var kind = fetch(Int(0), label.unsafe_ptr(), Int(0))
        if not kind:
            clear_errors(lib)
            raise Error("ERR_CRYPTO_UNKNOWN_CIPHER: " + name)
        var ctx = 0
        var authenticated: Bool
        try:
            ctx = require_pointer(lib, allocate(), "Cipher initialization")
            authenticated = _Setup(kind, encrypt).start(lib, ctx, key, iv)
        except problem:
            if ctx:
                drop(ctx)
            raise problem^
        finally:
            release(kind)
        self.owner = library^
        self.ctx = ctx
        self.encrypt = encrypt
        self.authenticated = authenticated
        self.tagged = False
        self.saved = []

    def __deinit__(deinit self):
        self._close()

    def _close(mut self):
        if self.ctx:
            try:
                var free = self.owner.crypto().get_function[NoneType]("EVP_CIPHER_CTX_free")
                free(self.ctx)
                self.ctx = 0
            except:
                abort()

    def update(mut self, data: Span[UInt8, _]) raises -> List[UInt8]:
        if not self.ctx:
            raise Error("Trying to add data in unsupported state")
        var result = List[UInt8](unsafe_uninit_length=len(data) + 32)
        var size = update(self.owner.crypto(), self.ctx, Int(result.unsafe_ptr()), data)
        result.shrink(size)
        return result^

    def aad(mut self, data: Span[UInt8, _]) raises:
        if not self.ctx or not self.authenticated:
            raise invalid_state()
        _ = update(self.owner.crypto(), self.ctx, 0, data)

    def authenticate(mut self, data: Span[UInt8, _]) raises:
        if not self.ctx or self.encrypt or not self.authenticated or self.tagged:
            raise invalid_state()
        if len(data) != 16:
            raise Error("ERR_CRYPTO_INVALID_AUTH_TAG: Expected a 16 byte tag")
        control(self.owner.crypto(), self.ctx, SET_TAG, len(data), Int(data.unsafe_ptr()))
        self.tagged = True

    def tag(self) raises -> List[UInt8]:
        if not self.saved:
            raise invalid_state()
        return self.saved.copy()

    def padding(mut self, enabled: Bool) raises:
        if not self.ctx:
            raise invalid_state()
        ref lib = self.owner.crypto()
        var pad = lib.get_function[Int32]("EVP_CIPHER_CTX_set_padding")
        require_success(lib, pad(self.ctx, Int32(enabled)), "Padding")

    def finish(mut self) raises -> List[UInt8]:
        if not self.ctx:
            raise invalid_state()
        var verify = self.authenticated and not self.encrypt
        try:
            if verify and not self.tagged:
                raise invalid_state()
            ref lib = self.owner.crypto()
            var result = List[UInt8](unsafe_uninit_length=32)
            var size = finish(lib, self.ctx, Int(result.unsafe_ptr()))
            result.shrink(size)
            if self.authenticated and self.encrypt:
                var tag = List[UInt8](length=16, fill=0)
                control(lib, self.ctx, GET_TAG, len(tag), Int(tag.unsafe_ptr()))
                self.saved = tag^
            return result^
        except problem:
            if verify:
                raise Error("Unsupported state or unable to authenticate data")
            raise problem^
        finally:
            self._close()


@fieldwise_init
struct _Setup(TrivialRegisterPassable):
    var kind: Int
    var encrypt: Bool

    def start(self, lib: OwnedDLHandle, ctx: Int, key: Span[UInt8, _], iv: Span[UInt8, _]) raises -> Bool:
        var size = len(iv)
        var begin = lib.get_function[Int32]("EVP_CipherInit_ex")
        var flags = lib.get_function[UInt64]("EVP_CIPHER_get_flags")
        var key_length = lib.get_function[Int32]("EVP_CIPHER_get_key_length")
        var iv_length = lib.get_function[Int32]("EVP_CIPHER_get_iv_length")
        if len(key) != Int(key_length(self.kind)):
            raise Error("ERR_CRYPTO_INVALID_KEYLEN: Invalid key length")
        var direction = Int32(self.encrypt)
        require_success(lib, begin(ctx, self.kind, Int(0), Int(0), Int(0), direction), "Cipher")
        var aead = flags(self.kind) & UInt64(0x200000) != 0
        if aead:
            control(lib, ctx, IV_LENGTH, size, 0)
        elif size != Int(iv_length(self.kind)):
            raise Error("ERR_CRYPTO_INVALID_IV: Invalid initialization vector")
        var address = Int(iv.unsafe_ptr()) if size else 0
        var status = begin(ctx, Int(0), Int(0), key.unsafe_ptr(), address, direction)
        require_success(lib, status, "Cipher key and IV")
        return aead
