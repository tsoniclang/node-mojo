from std.os import abort
from ..system.openssl import OpenSSL
from .algorithms import digest_type
from .material import require_success
from .pkey import require_pointer


struct DigestState(Movable):
    var owner: OpenSSL
    var context: Int

    def __init__(out self) raises:
        var owner = OpenSSL()
        ref lib = owner.crypto()
        _ = lib.get_function[NoneType]("EVP_MD_CTX_free")
        var allocate = lib.get_function[Int]("EVP_MD_CTX_new")
        var context = require_pointer(lib, allocate(), "Digest context")
        self.owner = owner^
        self.context = context

    def __deinit__(deinit self):
        self.close()

    def close(mut self):
        if self.context:
            try:
                var free = self.owner.crypto().get_function[NoneType]("EVP_MD_CTX_free")
                free(self.context)
                self.context = 0
            except:
                abort()

    def active(self) raises -> Int:
        if not self.context:
            raise Error("ERR_CRYPTO_HASH_FINALIZED: Digest already called")
        return self.context

    def start(mut self, name: String) raises:
        ref lib = self.owner.crypto()
        var md = digest_type(lib, name)
        var init = lib.get_function[Int32]("EVP_DigestInit_ex")
        require_success(lib, init(self.context, md, Int(0)), "Digest initialization")

    def update(mut self, data: Span[UInt8, _]) raises:
        var ctx = self.active()
        ref lib = self.owner.crypto()
        var add = lib.get_function[Int32]("EVP_DigestUpdate")
        require_success(lib, add(ctx, data.unsafe_ptr(), len(data)), "Digest update")


struct Hash(Movable):
    var digest: DigestState

    def __init__(out self, algorithm: String) raises:
        var state = DigestState()
        state.start(algorithm)
        self.digest = state^

    def __init__(out self, var state: DigestState):
        self.digest = state^

    def update(mut self, data: Span[UInt8, _]) raises:
        self.digest.update(data)

    def duplicate(self) raises -> Self:
        var ctx = self.digest.active()
        var other = DigestState()
        ref lib = other.owner.crypto()
        var clone = lib.get_function[Int32]("EVP_MD_CTX_copy_ex")
        require_success(lib, clone(other.context, ctx), "Digest copy")
        return Self(other^)

    def finish(mut self) raises -> List[UInt8]:
        var ctx = self.digest.active()
        try:
            ref lib = self.digest.owner.crypto()
            var finish = lib.get_function[Int32]("EVP_DigestFinal_ex")
            var output = List[UInt8](length=64, fill=0)
            var size = UInt32(0)
            require_success(lib, finish(ctx, output.unsafe_ptr(), Pointer(to=size)), "Digest final")
            output.shrink(Int(size))
            return output^
        finally:
            self.digest.close()


struct Hmac(Movable):
    var digest: DigestState

    def __init__(out self, algorithm: String, key: Span[UInt8, _]) raises:
        var state = DigestState()
        ref lib = state.owner.crypto()
        var md = digest_type(lib, algorithm)
        var load = lib.get_function[Int]("EVP_PKEY_new_raw_private_key_ex")
        var release = lib.get_function[NoneType]("EVP_PKEY_free")
        var init = lib.get_function[Int32]("EVP_DigestSignInit")
        var kind = String("HMAC\0")
        var bytes = Int(key.unsafe_ptr()) if len(key) else Int(kind.as_bytes().unsafe_ptr())
        var handle = load(Int(0), kind.as_bytes().unsafe_ptr(), Int(0), bytes, len(key))
        if not handle:
            raise Error("ERR_CRYPTO_OPERATION_FAILED: HMAC key")
        try:
            var status = init(state.context, Int(0), md, Int(0), handle)
            require_success(lib, status, "HMAC initialization")
        finally:
            release(handle)
        self.digest = state^

    def update(mut self, data: Span[UInt8, _]) raises:
        var ctx = self.digest.active()
        ref lib = self.digest.owner.crypto()
        var add = lib.get_function[Int32]("EVP_DigestSignUpdate")
        require_success(lib, add(ctx, data.unsafe_ptr(), len(data)), "HMAC update")

    def finish(mut self) raises -> List[UInt8]:
        var ctx = self.digest.context
        if not ctx:
            return []
        try:
            ref lib = self.digest.owner.crypto()
            var finish = lib.get_function[Int32]("EVP_DigestSignFinal")
            var output = List[UInt8](length=64, fill=0)
            var size = UInt(64)
            require_success(lib, finish(ctx, output.unsafe_ptr(), Pointer(to=size)), "HMAC final")
            output.shrink(Int(size))
            return output^
        finally:
            self.digest.close()
