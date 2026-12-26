from std.builtin.globals import global_constant


# Eight tables for the reflected IEEE polynomial, indexed by byte position.
def _tables() -> Array[UInt32, 2048]:
    var table = Array[UInt32, 2048](fill=0)
    for i in range(256):
        var c = UInt32(i)
        for _ in range(8):
            c = (c >> 1) ^ (UInt32(0xEDB88320) * (c & 1))
        table[i] = c
    for i in range(256, 2048):
        var prev = table[i - 256]
        table[i] = (prev >> 8) ^ table[Int(prev & 0xff)]
    return table^


comptime _TABLE = _tables()


def checksum(data: Span[UInt8, _], seed: UInt32) -> UInt32:
    ref rows = global_constant[_TABLE]()
    var crc = seed ^ UInt32(0xFFFFFFFF)
    var i = 0
    var n = len(data)

    while i + 8 <= n:
        var word = UInt32(data[i])
        word |= (UInt32(data[i + 1]) << 8)
        word |= (UInt32(data[i + 2]) << 16)
        word |= (UInt32(data[i + 3]) << 24)
        crc ^= word

        var value = rows[7 * 256 + Int(crc & UInt32(0xFF))]
        value ^= rows[6 * 256 + Int((crc >> 8) & UInt32(0xFF))]
        value ^= rows[5 * 256 + Int((crc >> 16) & UInt32(0xFF))]
        value ^= rows[4 * 256 + Int((crc >> 24) & UInt32(0xFF))]
        value ^= rows[3 * 256 + Int(data[i + 4])]
        value ^= rows[2 * 256 + Int(data[i + 5])]
        value ^= rows[1 * 256 + Int(data[i + 6])]
        value ^= rows[Int(data[i + 7])]
        crc = value
        i += 8

    while i < n:
        crc = (crc >> 8) ^ rows[Int((crc ^ UInt32(data[i])) & UInt32(0xFF))]
        i += 1

    return crc ^ UInt32(0xFFFFFFFF)
