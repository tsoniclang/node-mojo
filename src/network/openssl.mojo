from std.ffi import OwnedDLHandle, RTLD
from std.sys import size_of


comptime OPENSSL_INIT_NO_ATEXIT = UInt64(0x00080000)


struct OpenSSL(Defaultable, Movable):
    var _crypto: Optional[OwnedDLHandle]
    var _tls: Optional[OwnedDLHandle]

    def __init__(out self):
        self._crypto = None
        self._tls = None

    def crypto(mut self) raises -> ref[origin_of(self._crypto.value())] OwnedDLHandle:
        if not self._crypto:
            var library = OwnedDLHandle("libcrypto.so.3", RTLD.NOW | RTLD.NODELETE)
            # Workers may still be running when the program returns.
            var initialize = library.get_function[Int32]("OPENSSL_init_crypto")
            if initialize(OPENSSL_INIT_NO_ATEXIT, Int(0)) != 1:
                raise Error("libcrypto.so.3: OPENSSL_init_crypto failed")
            self._crypto = library^
        return self._crypto.value()

    def tls(mut self) raises -> ref[origin_of(self._tls.value())] OwnedDLHandle:
        if not self._tls:
            _ = self.crypto()
            self._tls = OwnedDLHandle("libssl.so.3", RTLD.NOW | RTLD.NODELETE)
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
    # Linux x86-64 uses the same representation for dlsym and a thin C function.
    # The caller retains library through the last call, including deinitialization.
    comptime assert size_of[F]() == size_of[Int]()
    var address = library.get_symbol[NoneType](name)
    if not address:
        raise Error("Missing OpenSSL 3 symbol " + name)
    var value = address.value()
    return Pointer(to=value).unsafe_bitcast[F]()[]
