from std.ffi import OwnedDLHandle, RTLD
from std.sys import size_of
from .libraries import CRYPTO, SSL


comptime OPENSSL_INIT_NO_ATEXIT = UInt64(0x00080000)


def load_crypto() raises -> OwnedDLHandle:
    var library = OwnedDLHandle(CRYPTO, RTLD.NOW | RTLD.NODELETE)
    # Workers may still be running when the program returns.
    var initialize = library.get_function[Int32]("OPENSSL_init_crypto")
    if initialize(OPENSSL_INIT_NO_ATEXIT, Int(0)) != 1:
        raise Error(String(CRYPTO, ": OPENSSL_init_crypto failed"))
    return library^


struct OpenSSL(Defaultable, Movable):
    var _crypto: Optional[OwnedDLHandle]
    var _tls: Optional[OwnedDLHandle]

    def __init__(out self):
        self._crypto = None
        self._tls = None

    def crypto(mut self) raises -> ref[origin_of(self._crypto.value())] OwnedDLHandle:
        if not self._crypto:
            self._crypto = load_crypto()
        return self._crypto.value()

    def tls(mut self) raises -> ref[origin_of(self._tls.value())] OwnedDLHandle:
        if not self._tls:
            _ = self.crypto()
            self._tls = OwnedDLHandle(SSL, RTLD.NOW | RTLD.NODELETE)
        return self._tls.value()


def clear_errors(crypto: OwnedDLHandle) raises:
    var clear = crypto.get_function[NoneType]("ERR_clear_error")
    clear()


def take_error(crypto: OwnedDLHandle) raises -> UInt64:
    var first = crypto.get_function[UInt64]("ERR_get_error")
    var code = first()
    if code != 0:
        clear_errors(crypto)
    return code


def symbol[F: TrivialRegisterPassable](library: OwnedDLHandle, name: String) raises -> F:
    # Both supported hosts use the same representation for dlsym and a thin C function.
    # The caller retains library through the last call, including deinitialization.
    comptime assert size_of[F]() == size_of[Int]()
    var address = library.get_symbol[NoneType](name)
    if not address:
        raise Error("Missing OpenSSL 3 symbol " + name)
    var value = address.value()
    return Pointer(to=value).unsafe_bitcast[F]()[]


comptime _Input = Pointer[UInt8, ImmUnsafeAnyOrigin]
comptime _Output = Pointer[UInt8, MutUnsafeAnyOrigin]


# Resolve these two for an independent worker too, without preparing the stream operations.
struct DigestNames(Movable):
    var clear: def() thin abi(.c)
    var lookup: def(_Input) thin abi(.c) -> Int

    def __init__(out self, lib: OwnedDLHandle) raises:
        self.clear = symbol[def() thin abi(.c)](lib, "ERR_clear_error")
        self.lookup = symbol[def(_Input) thin abi(.c) -> Int](lib, "EVP_get_digestbyname")

    def find(self, label: ImmSpan[UInt8, _]) -> Int:
        return self.lookup(label.unsafe_ptr().unsafe_origin_cast[ImmUnsafeAnyOrigin]())


# OSSL_PARAM in openssl/core.h on both supported ABIs.
@fieldwise_init
struct Parameter(TrivialRegisterPassable):
    var key: Int
    var kind: UInt32
    var data: Int
    var size: UInt
    var returned: UInt


comptime _Parameters = Pointer[Parameter, MutUnsafeAnyOrigin]
comptime _HashLength = Pointer[UInt32, MutUnsafeAnyOrigin]
comptime _MacLength = Pointer[UInt, MutUnsafeAnyOrigin]


struct DigestCalls(Movable):
    var library: OwnedDLHandle
    var names: DigestNames
    var allocate: def() thin abi(.c) -> Int
    var release: def(Int) thin abi(.c)
    var duplicate: def(Int, Int) thin abi(.c) -> Int32
    var start: def(Int, Int, Int) thin abi(.c) -> Int32
    var update: def(Int, _Input, Int) thin abi(.c) -> Int32
    var finish: def(Int, _Output, _HashLength) thin abi(.c) -> Int32
    var mac_fetch: def(Int, _Input, Int) thin abi(.c) -> Int
    var mac_free: def(Int) thin abi(.c)
    var mac_create: def(Int) thin abi(.c) -> Int
    var mac_release: def(Int) thin abi(.c)
    var mac_init: def(Int, _Input, Int, _Parameters) thin abi(.c) -> Int32
    var mac_update: def(Int, _Input, Int) thin abi(.c) -> Int32
    var mac_final: def(Int, _Output, _MacLength, Int) thin abi(.c) -> Int32

    def __init__(out self) raises:
        var lib = load_crypto()
        self.names = DigestNames(lib)
        self.allocate = symbol[def() thin abi(.c) -> Int](lib, "EVP_MD_CTX_new")
        self.release = symbol[def(Int) thin abi(.c)](lib, "EVP_MD_CTX_free")
        self.duplicate = symbol[def(Int, Int) thin abi(.c) -> Int32](lib, "EVP_MD_CTX_copy_ex")
        self.start = symbol[def(Int, Int, Int) thin abi(.c) -> Int32](lib, "EVP_DigestInit_ex")
        self.update = symbol[def(Int, _Input, Int) thin abi(.c) -> Int32](lib, "EVP_DigestUpdate")
        self.finish = symbol[def(Int, _Output, _HashLength) thin abi(.c) -> Int32](lib, "EVP_DigestFinal_ex")
        self.mac_fetch = symbol[def(Int, _Input, Int) thin abi(.c) -> Int](lib, "EVP_MAC_fetch")
        self.mac_free = symbol[def(Int) thin abi(.c)](lib, "EVP_MAC_free")
        self.mac_create = symbol[def(Int) thin abi(.c) -> Int](lib, "EVP_MAC_CTX_new")
        self.mac_release = symbol[def(Int) thin abi(.c)](lib, "EVP_MAC_CTX_free")
        self.mac_init = symbol[def(Int, _Input, Int, _Parameters) thin abi(.c) -> Int32](lib, "EVP_MAC_init")
        self.mac_update = symbol[def(Int, _Input, Int) thin abi(.c) -> Int32](lib, "EVP_MAC_update")
        self.mac_final = symbol[def(Int, _Output, _MacLength, Int) thin abi(.c) -> Int32](lib, "EVP_MAC_final")
        self.library = lib^
