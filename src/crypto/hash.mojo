from std.sys import size_of
from ..system.errors import terminated
from std.memory import ArcPointer
from ..system.openssl import DigestCalls, Parameter
from .algorithms import digest_type
from .material import require_success
from .pkey import require_pointer


struct DigestState(Movable):
    var calls: ArcPointer[DigestCalls]
    var context: Int

    def __init__(out self, var calls: ArcPointer[DigestCalls]) raises:
        self.context = require_pointer(calls[].library, calls[].allocate(), "Digest context")
        self.calls = calls^

    def __deinit__(deinit self):
        self.close()

    def close(mut self):
        if self.context:
            self.calls[].release(self.context)
            self.context = 0

    def active(self) raises -> Int:
        if not self.context:
            raise Error("ERR_CRYPTO_HASH_FINALIZED: Digest already called")
        return self.context

    def start(mut self, name: String) raises:
        ref lib = self.calls[].library
        var md = digest_type(lib, self.calls[].names, name)
        var init = self.calls[].start
        require_success(lib, init(self.context, md, Int(0)), "Digest initialization")

    def update(mut self, data: ImmSpan[UInt8, _]) raises:
        var ctx = self.active()
        ref lib = self.calls[].library
        var add = self.calls[].update
        require_success(lib, add(ctx, data.unsafe_ptr().unsafe_origin_cast[ImmUnsafeAnyOrigin](), len(data)), "Digest update")


struct Hash(Movable):
    var digest: DigestState

    def __init__(out self, var calls: ArcPointer[DigestCalls], algorithm: String) raises:
        var state = DigestState(calls^)
        state.start(algorithm)
        self.digest = state^

    def __init__(out self, var state: DigestState):
        self.digest = state^

    def update(mut self, data: ImmSpan[UInt8, _]) raises:
        self.digest.update(data)

    def duplicate(self) raises -> Self:
        var ctx = self.digest.active()
        var other = DigestState(self.digest.calls)
        ref lib = other.calls[].library
        var clone = other.calls[].duplicate
        require_success(lib, clone(other.context, ctx), "Digest copy")
        return Self(other^)

    def finish(mut self) raises -> List[UInt8]:
        var ctx = self.digest.active()
        try:
            ref lib = self.digest.calls[].library
            var finish = self.digest.calls[].finish
            var output = List[UInt8](unsafe_uninit_length=64)
            var size = UInt32(0)
            require_success(lib, finish(ctx, output.unsafe_ptr().unsafe_origin_cast[MutUnsafeAnyOrigin](), Pointer(to=size).unsafe_origin_cast[MutUnsafeAnyOrigin]()), "Digest final")
            output.shrink(Int(size))
            return output^
        finally:
            self.digest.close()


def create_mac(calls: DigestCalls, name: ImmSpan[UInt8, _]) raises -> Int:
    var mac = calls.mac_fetch(0, name.unsafe_ptr().unsafe_origin_cast[ImmUnsafeAnyOrigin](), 0)
    _ = require_pointer(calls.library, mac, "HMAC provider")
    try:
        return require_pointer(calls.library, calls.mac_create(mac), "HMAC context")
    finally:
        calls.mac_free(mac)


def start_mac(
    calls: DigestCalls, context: Int, label: ImmSpan[UInt8, _], name: ImmSpan[UInt8, _], key: ImmSpan[UInt8, _]
) raises:
    comptime assert size_of[Parameter]() == 40
    # OSSL_PARAM_UTF8_STRING followed by OSSL_PARAM_END.
    var params: Array[Parameter, 2] = [
        Parameter(Int(label.unsafe_ptr()), 4, Int(name.unsafe_ptr()), UInt(len(name) - 1), ~UInt(0)),
        Parameter(0, 0, 0, 0, 0),
    ]
    var data = label.unsafe_ptr().unsafe_origin_cast[ImmUnsafeAnyOrigin]()
    if len(key):
        data = key.unsafe_ptr().unsafe_origin_cast[ImmUnsafeAnyOrigin]()
    var status = calls.mac_init(context, data, len(key), params.unsafe_ptr().unsafe_origin_cast[MutUnsafeAnyOrigin]())
    require_success(calls.library, status, "HMAC initialization")


struct Hmac(Movable):
    var calls: ArcPointer[DigestCalls]
    var context: Int

    def __init__(out self, var calls: ArcPointer[DigestCalls], algorithm: String, key: ImmSpan[UInt8, _]) raises:
        var name = terminated(algorithm)
        calls[].names.clear()
        var ctx = create_mac(calls[], "HMAC\0".as_bytes())
        try:
            start_mac(calls[], ctx, "digest\0".as_bytes(), Span(name), key)
        except problem:
            calls[].mac_release(ctx)
            _ = digest_type(calls[].library, calls[].names, algorithm)
            raise problem^
        self.calls = calls^
        self.context = ctx

    def __deinit__(deinit self):
        self.close()

    def close(mut self):
        if self.context:
            self.calls[].mac_release(self.context)
            self.context = 0

    def update(mut self, data: ImmSpan[UInt8, _]) raises:
        if not self.context:
            raise Error("ERR_CRYPTO_HASH_FINALIZED: Digest already called")
        var status = self.calls[].mac_update(self.context, data.unsafe_ptr().unsafe_origin_cast[ImmUnsafeAnyOrigin](), len(data))
        require_success(self.calls[].library, status, "HMAC update")

    def finish(mut self) raises -> List[UInt8]:
        if not self.context:
            return []
        try:
            var output = List[UInt8](unsafe_uninit_length=64)
            var size = UInt(0)
            var status = self.calls[].mac_final(self.context, output.unsafe_ptr().unsafe_origin_cast[MutUnsafeAnyOrigin](), Pointer(to=size).unsafe_origin_cast[MutUnsafeAnyOrigin](), 64)
            require_success(self.calls[].library, status, "HMAC final")
            output.shrink(Int(size))
            return output^
        finally:
            self.close()
