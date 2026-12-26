from std.ffi import OwnedDLHandle
from std.memory import ArcPointer
from ..system.openssl import symbol

comptime _Out = Pointer[Int, MutUnsafeAnyOrigin]
comptime _Ext = def(Int, UInt32, _Out, _Out) thin abi(.c) -> Int32
comptime _App = def(Int, Int32) thin abi(.c) -> Int
comptime _Bytes = Pointer[UInt8, ImmUnsafeAnyOrigin]


# One immutable pair of entry points per SSL_CTX, one mutable choice per SSL.
struct Hooks(Movable):
    var extension: _Ext
    var app: _App

    def __init__(out self, ssl: OwnedDLHandle) raises:
        self.extension = symbol[_Ext](ssl, "SSL_client_hello_get0_ext")
        self.app = symbol[_App](ssl, "SSL_get_ex_data")


struct Hello(Movable):
    var suspend: Bool
    var rejected: Bool
    var name: String
    var offered: List[UInt8]
    var protocols: List[UInt8]
    var require_match: Bool

    def __init__(out self, pause: Bool, protocols: List[UInt8]):
        self.suspend = pause
        self.rejected = False
        self.name = ""
        self.offered = List[UInt8]()
        self.protocols = protocols.copy()
        self.require_match = False


comptime _Context = Pointer[Hooks, ImmUnsafeUntrackedOrigin]
comptime _Hello = Pointer[Hello, MutUnsafeUntrackedOrigin]
comptime _Byte = Pointer[UInt8, MutUnsafeUntrackedOrigin]


def _size(bytes: Span[UInt8, _]) -> Int:
    return (Int(bytes[0]) << 8) | Int(bytes[1])


def _copy(mut target: Hello, extension: _Ext, ssl: Int, kind: UInt32) -> Bool:
    var address = 0
    var count = 0
    var ok = extension(ssl, kind, Pointer(to=address).unsafe_origin_cast[MutUnsafeAnyOrigin](),
                       Pointer(to=count).unsafe_origin_cast[MutUnsafeAnyOrigin]())
    if not ok:
        return True
    if count < 2 or count > 65535:
        return False
    var data = Span[UInt8, ImmUnsafeAnyOrigin](unsafe_ptr=_Bytes(unsafe_from_address=address), length=count)
    if _size(data) != count - 2:
        return False
    if kind == 0:
        if count < 6 or data[2] != 0 or _size(data[3:]) != count - 5:
            return False
        for byte in data[5:]:
            if byte == 0 or byte > 127:
                return False
        target.name = String(from_utf8_lossy=data[5:])
    else:
        target.offered.extend(data[2:])
    return True


def _hello(ssl: Int, alert: Pointer[Int32, MutUnsafeUntrackedOrigin], hooks: _Context) abi(.c) -> Int32:
    var pointer = hooks[].app(ssl, 0)
    if not pointer:
        alert[] = 80
        return 0
    ref target = _Hello(unsafe_from_address=pointer)[]
    if target.rejected:
        alert[] = 112  # unrecognized_name
        return 0
    if not target.suspend:
        return 1
    if not _copy(target, hooks[].extension, ssl, 0) or not _copy(target, hooks[].extension, ssl, 16):
        alert[] = 50  # decode_error
        return 0
    target.suspend = False
    return -1  # SSL_CLIENT_HELLO_RETRY


def _choose(
    ssl: Int, selected: _Out, size: _Byte, raw: _Bytes, length: UInt32, hooks: _Context
) abi(.c) -> Int32:
    var pointer = hooks[].app(ssl, 0)
    if not pointer:
        return 2
    ref target = _Hello(unsafe_from_address=pointer)[]
    var offered = Span[UInt8, ImmUnsafeAnyOrigin](unsafe_ptr=raw, length=Int(length))
    ref local = target.protocols
    var mine = 0
    while mine < len(local):
        var width = Int(local[mine])
        var from_peer = 0
        while from_peer < len(offered):
            var count = Int(offered[from_peer])
            if count == 0 or from_peer + 1 + count > len(offered):
                return 2
            if count == width:
                var equal = True
                for i in range(count):
                    if local[mine + 1 + i] != offered[from_peer + 1 + i]:
                        equal = False
                        break
                if equal:
                    selected[] = Int(raw.unsafe_offset(from_peer + 1))
                    size[] = UInt8(width)
                    return 0
            from_peer += 1 + count
        mine += 1 + width
    return Int32(2 if target.require_match else 3)


def install(ssl: OwnedDLHandle, context: Int) raises -> ArcPointer[Hooks]:
    var hooks = ArcPointer(Hooks(ssl))
    var suspend = ssl.get_function[NoneType]("SSL_CTX_set_client_hello_cb")
    var select = ssl.get_function[NoneType]("SSL_CTX_set_alpn_select_cb")
    suspend(context, _hello, Pointer(to=hooks[]))
    select(context, _choose, Pointer(to=hooks[]))
    return hooks^
