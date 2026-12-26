from std.ffi import OwnedDLHandle
from std.os import abort
from ..system.openssl import OpenSSL, clear_errors, take_error


struct Details(Copyable, Movable):
    var name: String
    var hash: Optional[String]
    var curve: Optional[String]
    var length: Optional[Int32]
    var modulus: Optional[Int32]
    var exponent: Optional[List[UInt8]]
    var kind: String
    var extractable: Bool
    var usages: List[String]

    def __init__(out self, name: String, hash: Optional[String], curve: Optional[String], length: Optional[Int32]):
        self.name = name
        self.hash = hash.copy()
        self.curve = curve.copy()
        self.length = length
        self.modulus = None
        self.exponent = None
        self.kind = ""
        self.extractable = False
        self.usages = []


struct Secret(Movable):
    var data: List[UInt8]
    var owner: OpenSSL

    def __init__(out self, var data: List[UInt8]) raises:
        var owner = OpenSSL()
        _ = owner.crypto().get_function[NoneType]("OPENSSL_cleanse")
        self.owner = owner^
        self.data = data^

    def __deinit__(deinit self):
        self._wipe()

    def _wipe(mut self):
        if len(self.data) != 0:
            try:
                var wipe = self.owner.crypto().get_function[NoneType]("OPENSSL_cleanse")
                wipe(self.data.unsafe_ptr(), len(self.data))
            except:
                abort()


struct PKey(Movable):
    var owner: OpenSSL
    var address: Int

    def __init__(out self) raises:
        var owner = OpenSSL()
        _ = owner.crypto().get_function[NoneType]("EVP_PKEY_free")
        self.owner = owner^
        self.address = 0

    def __deinit__(deinit self):
        if self.address != 0:
            self._free()

    def _free(mut self):
        try:
            var free = self.owner.crypto().get_function[NoneType]("EVP_PKEY_free")
            free(self.address)
        except:
            abort()


struct Key(Movable):
    var info: Details
    var secret: Optional[Secret]
    var asymmetric: Optional[PKey]

    def __init__(out self, var info: Details, var material: Secret):
        self.info = info^
        self.secret = material^
        self.asymmetric = None

    def __init__(out self, var info: Details, var material: PKey):
        self.info = info^
        self.asymmetric = material^
        self.secret = None


def invalid(detail: String) -> Error:
    return Error("ERR_INVALID_ARG_VALUE: " + detail)


def require_success(lib: OwnedDLHandle, status: Int32, detail: String) raises:
    if status != 1:
        _ = take_error(lib)
        raise invalid(detail)


def generate(lib: OwnedDLHandle, data: MutSpan[UInt8, _]) raises:
    var random = lib.get_function[Int32]("RAND_bytes")
    if len(data) != 0:
        clear_errors(lib)
        require_success(lib, random(data.unsafe_ptr(), Int32(len(data))), "Random generation failed")
