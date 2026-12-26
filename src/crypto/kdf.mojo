from std.ffi import OwnedDLHandle
from ..system.openssl import OpenSSL, DigestNames, clear_errors
from .algorithms import digest_type
from .derivation import Derivation


@fieldwise_init
struct Scrypt(Movable):
    var n: Optional[UInt32]
    var r: Optional[UInt32]
    var p: Optional[UInt32]
    var maximum: Optional[UInt32]

    def derive(
        self, lib: OwnedDLHandle, password: Span[UInt8, _], salt: Span[UInt8, _], mut output: List[UInt8]
    ) raises:
        var call = lib.get_function[Int32]("EVP_PBE_scrypt")
        var n = UInt64(self.n.value()) if self.n else UInt64(16384)
        var r = UInt64(self.r.value()) if self.r else UInt64(8)
        var p = UInt64(self.p.value()) if self.p else UInt64(1)
        var maximum = UInt64(self.maximum.value()) if self.maximum else UInt64(33554432)
        clear_errors(lib)
        var status = call(password.unsafe_ptr(), len(password), salt.unsafe_ptr(), len(salt),
                          n, r, p, maximum, output.unsafe_ptr(), len(output))
        if status != 1:
            clear_errors(lib)
            raise Error("ERR_CRYPTO_INVALID_SCRYPT_PARAMS: Invalid scrypt parameters")


@fieldwise_init
struct Settings(Movable):
    var length: UInt32
    var digest: String
    var iterations: Optional[UInt32]
    var cost: Optional[Scrypt]

    @staticmethod
    def pbkdf(iterations: UInt32, length: UInt32, digest: String) -> Self:
        return Self(length, digest, iterations, None)

    @staticmethod
    def hkdf(digest: String, length: UInt32) -> Self:
        return Self(length, digest, None, None)

    @staticmethod
    def scrypt(length: UInt32, var cost: Scrypt) -> Self:
        return Self(length, "", None, cost^)

    def result(self, data: Span[UInt8, _], salt: Span[UInt8, _], info: Span[UInt8, _]) raises -> List[UInt8]:
        if Bool(self.iterations) and self.length > 2147483647:
            raise Error("ERR_OUT_OF_RANGE: PBKDF2 result does not fit an int")
        var owner = OpenSSL()
        ref lib = owner.crypto()
        var wipe = lib.get_function[NoneType]("OPENSSL_cleanse")
        var result = List[UInt8](length=Int(self.length), fill=0)
        try:
            if self.cost:
                self.cost.value().derive(lib, data, salt, result)
            else:
                self.expand(lib, data, salt, info, result)
        except problem:
            wipe(result.unsafe_ptr(), len(result))
            raise problem^
        return result^

    def expand(
        self, lib: OwnedDLHandle, data: Span[UInt8, _], salt: Span[UInt8, _],
        info: Span[UInt8, _], mut result: List[UInt8]
    ) raises:
        var md = digest_type(lib, DigestNames(lib), self.digest)
        var flags = lib.get_function[UInt64]("EVP_MD_get_flags")
        if flags(md) & 2:
            raise Error("ERR_OSSL_XOF_DIGESTS_NOT_ALLOWED: Variable length digest")
        if max(len(data), len(salt)) > 2147483647:
            raise Error("ERR_OUT_OF_RANGE: Key or salt too long")
        var derive = Derivation(md)
        if self.iterations:
            var count = self.iterations.value()
            if not count or count > 2147483647:
                raise Error("ERR_OUT_OF_RANGE: Invalid iteration count")
            derive.pbkdf(lib, data, salt, Int32(count), result)
        else:
            if len(info) > 2147483647:
                raise Error("ERR_OUT_OF_RANGE: HKDF info does not fit an int")
            if result:
                derive.hkdf(lib, data, salt, info, result)
