# A positive width gives one scalar. Zero means incomplete input.
# A negative width gives the malformed prefix consumed by one replacement.
def utf8_width(data: Span[UInt8, _], i: Int) -> Int:
    var first = Int(data[i])
    if first < 0x80:
        return 1
    if first < 0xC2 or first > 0xF4:
        return -1
    var width = 2 if first < 0xE0 else (3 if first < 0xF0 else 4)
    for offset in range(1, width):
        if i + offset == len(data):
            return 0
        var byte = Int(data[i + offset])
        if byte < 0x80 or byte > 0xBF:
            return -offset
        if offset == 1:
            if (first == 0xE0 and byte < 0xA0) or (first == 0xED and byte >= 0xA0):
                return -1
            if (first == 0xF0 and byte < 0x90) or (first == 0xF4 and byte >= 0x90):
                return -1
    return width


def utf8_value(data: Span[UInt8, _], i: Int, width: Int) -> Int:
    if width == 1:
        return Int(data[i])
    var value = Int(data[i]) & (0x7F >> width)
    for offset in range(1, width):
        value = (value << 6) | Int(data[i + offset] & 63)
    return value


def little(data: Span[UInt8, _], i: Int) -> Int:
    return Int(data[i]) | (Int(data[i + 1]) << 8)


def utf16_width(data: Span[UInt8, _], i: Int) -> Int:
    if i + 1 == len(data):
        return 0
    var unit = little(data, i)
    if unit < 0xD800 or unit > 0xDFFF:
        return 2
    if unit >= 0xDC00:
        return -2
    if i + 3 >= len(data):
        return 0
    var low = little(data, i + 2)
    return 4 if low >= 0xDC00 and low <= 0xDFFF else -2


def utf16_value(data: Span[UInt8, _], i: Int, width: Int) -> Int:
    var first = little(data, i)
    if width == 2:
        return first
    return 0x10000 + ((first - 0xD800) << 10) + little(data, i + 2) - 0xDC00


def append_utf8(cp: Int, mut result: List[UInt8]):
    if cp <= 0x7F:
        result.append(UInt8(cp))
    elif cp <= 0x7FF:
        result.append(UInt8(0xC0 | (cp >> 6)))
        result.append(UInt8(0x80 | (cp & 0x3F)))
    elif cp <= 0xFFFF:
        result.append(UInt8(0xE0 | (cp >> 12)))
        result.append(UInt8(0x80 | ((cp >> 6) & 0x3F)))
        result.append(UInt8(0x80 | (cp & 0x3F)))
    else:
        result.append(UInt8(0xF0 | (cp >> 18)))
        result.append(UInt8(0x80 | ((cp >> 12) & 0x3F)))
        result.append(UInt8(0x80 | ((cp >> 6) & 0x3F)))
        result.append(UInt8(0x80 | (cp & 0x3F)))


def hexadecimal(bytes: Span[UInt8, _]) -> String:
    var digits = "0123456789abcdef".as_bytes()
    var result = String(unsafe_uninit_length=2 * len(bytes))
    var to = result.unsafe_ptr_mut()
    for index in range(len(bytes)):
        to.unsafe_offset(2 * index)[] = digits[Int(bytes[index] >> 4)]
        to.unsafe_offset(2 * index + 1)[] = digits[Int(bytes[index] & 15)]
    return result^
