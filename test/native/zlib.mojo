from tsonic_native.node_mojo.zlib.codec import Engine, Settings, whole
from check import check, section
from tsonic_native.node_mojo.zlib.crc32 import checksum


def ref_crc(data: Span[UInt8, _], seed: UInt32) -> UInt32:
    var crc = seed ^ UInt32(0xFFFFFFFF)
    for i in range(len(data)):
        crc = crc ^ UInt32(data[i])
        for _ in range(8):
            if (crc & UInt32(1)) != 0:
                crc = (crc >> 1) ^ UInt32(0xEDB88320)
            else:
                crc = crc >> 1
    return crc ^ UInt32(0xFFFFFFFF)


def sample_data() -> List[UInt8]:
    var data: List[UInt8] = [0, 1, 2, 3, 255, 254, 128, 127]
    var i = 0
    while len(data) < 1024:
        data.append(UInt8((i * 73 + 19) % 256))
        i += 1
    return data^


def drain_split(method: String, source: Span[UInt8, _], dictionary: Span[UInt8, _]) raises -> List[UInt8]:
    var options = Settings(method, UInt32(64), Int64(1))
    var engine = Engine(options, False, dictionary)
    var result: List[UInt8] = []
    var offset = 0
    while offset < len(source):
        var end = min(offset + 17, len(source))
        var part = source[offset:end]
        var final = end == len(source)
        engine.begin(part, final)
        while True:
            var block = engine.next(part, dictionary)
            if not block:
                break
            result.extend(block.take())
        offset = end
    return result^


def rejected(method: String, source: Span[UInt8, _], maximum: Int64) -> String:
    var empty = List[UInt8]()
    try:
        _ = whole(Settings(method, UInt32(64), maximum), source, False, Span(empty))
        return ""
    except problem:
        return String(problem)


def round_trip(pack: String, unpack: String, original: List[UInt8]) raises:
    var empty = List[UInt8]()
    var packed = whole(Settings(pack, UInt32(64), None), Span(original), False, Span(empty))
    var streamed = drain_split(pack, Span(original), Span(empty))
    var exact = Settings(unpack, UInt32(64), Int64(len(original)))
    var plain = whole(exact, Span(streamed), False, Span(empty))
    check("complete result at the limit", plain == original)
    check("incremental round trip", drain_split(unpack, Span(packed), Span(empty)) == original)
    var error = rejected(unpack, Span(packed), Int64(len(original) - 1))
    check("output bound", error.startswith("ERR_BUFFER_TOO_LARGE"))
    var truncated = Span(packed)[:len(packed) - 1]
    check("incomplete stream", rejected(unpack, truncated, Int64(4096)) != "")


def exercise() raises:
    var original = sample_data()
    round_trip("gzip", "gunzip", original)
    round_trip("deflate", "inflate", original)
    round_trip("deflateRaw", "inflateRaw", original)
    round_trip("brotliCompress", "brotliDecompress", original)
    round_trip("zstdCompress", "zstdDecompress", original)


def main() raises:
    section("own")
    exercise()
    var vec = List[UInt8]()
    for i in range(9):
        vec.append(UInt8(49 + i))
    var vec_span = Span(vec)
    check("known CRC", checksum(vec_span, UInt32(0)) == UInt32(0xCBF43926))
    check("seeded CRC", checksum(vec_span, UInt32(0x12345678)) == ref_crc(vec_span, UInt32(0x12345678)))

    var empty = List[UInt8]()
    var empty_span = Span(empty)
    check("empty CRC", checksum(empty_span, UInt32(0)) == UInt32(0))
    check("empty seeded CRC", checksum(empty_span, UInt32(0x12345678)) == UInt32(0x12345678))

    var sequence = List[UInt8]()
    for i in range(65):
        sequence.append(UInt8((i * 37 + 11) & 255))
    var all_span = Span(sequence)
    var first = checksum(all_span[0:17], UInt32(0))
    check("continued CRC", checksum(all_span[17:len(all_span)], first) == checksum(all_span, UInt32(0)))

    var base = List[UInt8]()
    for i in range(128):
        base.append(UInt8((i * 29 + 7) & 255))
    var base_span = Span(base)
    for offset in range(8):
        for length in range(65):
            var part = base_span[offset:offset + length]
            check("aligned and unaligned CRC", checksum(part, UInt32(0)) == ref_crc(part, UInt32(0)))
            check("aligned and unaligned seeded CRC", checksum(part, UInt32(0xA5A5A5A5)) == ref_crc(part, UInt32(0xA5A5A5A5)))
