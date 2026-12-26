from std.atomic import Atomic
from std.ffi import external_call
from std.os.path import normpath
from std.sys import size_of
from std.time import perf_counter_ns
from files import copied, run


def part(handle: Int, field: Int32) raises -> String:
    var value = Int(0)
    if external_call["curl_url_get", Int32](handle, field, Pointer(to=value), UInt32(0)):
        raise Error("URL field")
    try:
        return copied(value)
    finally:
        external_call["curl_free", NoneType](value)


def url() raises -> Int:
    var handle = external_call["curl_url", Int]()
    if not handle:
        raise Error("URL")
    try:
        var source = "https://example.org/docs/../guide/start?section=1#top\0".as_bytes()
        if external_call["curl_url_set", Int32](handle, Int32(0), source.unsafe_ptr(), UInt32(0)):
            raise Error("URL parse")
        var path = part(handle, 7)
        if part(handle, 5) != "example.org" or path != "/guide/start":
            raise Error(path)
        return len(path.as_bytes())
    finally:
        external_call["curl_url_cleanup", NoneType](handle)


def digest(data: Span[UInt8, _], keyed: Bool) raises -> Int:
    var key = String("sample key")
    var expected = String(
        "cdb208c11869d0a88351f64e1f883a1f276f997a754f0a147410f20474f675c1"
        if keyed else "d147c9d5f260f9e1991b277d145d31f04e04cab39b728d62ec210454351df5e3"
    )
    var digits = "0123456789abcdef".as_bytes()
    var total = 0
    var algorithm = external_call["EVP_sha256", Int]()
    if not algorithm:
        raise Error("sha256")
    for _ in range(2000):
        var raw = Array[UInt8, 32](fill=0)
        var size = UInt32(0)
        if keyed:
            var done = external_call["HMAC", Int](
                algorithm, key.as_bytes().unsafe_ptr(), Int32(len(key.as_bytes())),
                data.unsafe_ptr(), len(data), raw.unsafe_ptr(), Pointer(to=size)
            )
            if not done or size != 32:
                raise Error("HMAC")
        else:
            if not external_call["SHA256", Int](data.unsafe_ptr(), len(data), raw.unsafe_ptr()):
                raise Error("SHA256")
        var hex = List[UInt8](capacity=64)
        for i in range(32):
            hex.append(digits[Int(raw[i] >> 4)])
            hex.append(digits[Int(raw[i] & 15)])
        var value = String(unsafe_from_utf8=hex)
        if value != expected:
            raise Error("digest")
        total += len(value.as_bytes())
    return total


# z_stream for the system C ABI.
@fieldwise_init
struct Stream(TrivialRegisterPassable):
    var source: Int
    var available: UInt32
    var read: UInt64
    var destination: Int
    var space: UInt32
    var written: UInt64
    var message: Int
    var state: Int
    var allocate: Int
    var release: Int
    var context: Int
    var kind: Int32
    var checksum: UInt64
    var reserved: UInt64


def gzip(data: Span[UInt8, _]) raises -> Int:
    var bytes = List[UInt8](length=65536, fill=0)
    var stream = Stream(
        Int(data.unsafe_ptr()), UInt32(len(data)), 0, Int(bytes.unsafe_ptr()), UInt32(len(bytes)),
        0, 0, 0, 0, 0, 0, 0, 0, 0
    )
    var version = external_call["zlibVersion", Int]()
    var status = external_call["deflateInit2_", Int32](
        Pointer(to=stream), Int32(-1), Int32(8), Int32(31), Int32(8), Int32(0), version, Int32(size_of[Stream]())
    )
    if status:
        raise Error("deflateInit2")
    status = external_call["deflate", Int32](Pointer(to=stream), Int32(4))
    if external_call["deflateEnd", Int32](Pointer(to=stream)) or status != 1:
        raise Error("deflate")
    if bytes[0] != 31 or bytes[1] != 139:
        raise Error("gzip")
    return Int(stream.written)


def count_event(mut result: Atomic[UInt32], value: UInt32):
    result.store(result.load() + value)


@fieldwise_init
struct Listener(Copyable, Movable):
    var invoke: def(mut Atomic[UInt32], UInt32) thin -> None


def events() raises -> Int:
    var listeners = Dict[String, List[Listener]]()
    listeners["message"] = [Listener(count_event), Listener(count_event)]
    var total = Atomic[UInt32](0)
    for i in range(200000):
        var active = listeners["message"].copy()
        if not active:
            raise Error("listener")
        for item in active:
            item.invoke(total, UInt32(i % 7))
    listeners.clear()
    return Int(total.load())


def bench(name: String) raises -> Tuple[Int, Int]:
    var data = open("unicode", "r").read_bytes()
    var text = open("unicode", "r").read()
    var total = 0
    var start = perf_counter_ns()
    if name == "buffer":
        for i in range(1000):
            var bytes = List[UInt8](capacity=len(text.as_bytes()))
            bytes.extend(text.as_bytes())
            if len(bytes) != len(data) or bytes[i] != data[i]:
                raise Error("buffer")
            total += len(bytes)
    elif name == "url":
        for _ in range(50000):
            total += url()
    elif name == "path":
        for _ in range(50000):
            var path = normpath("/srv/site/../public//assets/./style.css")
            if path != "/srv/public/assets/style.css":
                raise Error(path)
            total += len(path.as_bytes())
    elif name == "hash" or name == "hmac":
        total = digest(Span(data), name == "hmac")
    elif name == "gzip":
        for _ in range(1000):
            total += gzip(Span(data))
    elif name == "events":
        total = events()
    else:
        total = run(name)
    return (Int(perf_counter_ns() - start), total)
