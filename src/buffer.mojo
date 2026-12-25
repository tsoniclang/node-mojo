from .text.bytes import append_utf8, utf8_width, utf8_value, utf16_width, utf16_value


def maxLengthNative() -> UInt64:
    return UInt64(0xFFFFFFFF)


def stringMaxLengthNative() -> UInt32:
    return 0xFFFFFFFF


# byteLength and transcode receive the original label. Unknown means
# a length fallback for one and a conversion error for the other.
def _name(label: String) -> String:
    var name = label.lower()
    if name == "utf-8":
        return "utf8"
    if name == "utf-16le" or name == "ucs2" or name == "ucs-2":
        return "utf16le"
    if name == "binary":
        return "latin1"
    return name^


def byteLengthText(text: String, encoding: String) -> UInt32:
    var label = _name(encoding)
    var data = text.as_bytes()
    var size = len(data)
    if label == "hex":
        return UInt32(size // 2)
    if label == "base64" or label == "base64url":
        for _ in range(2):
            if size > 0 and data[size - 1] == 61:
                size -= 1
        return UInt32((size * 3) // 4)
    var wide = label == "utf16le"
    if not wide and label != "ascii" and label != "latin1":
        return UInt32(size)
    var count = 0
    for byte in data:
        if byte < 0x80 or byte >= 0xC0:
            count += (4 if byte >= 0xF0 else 2) if wide else 1
    return UInt32(count)


def _hex_nibble(b: UInt8) -> Int:
    if b >= 0x30 and b <= 0x39:
        return Int(b) - 0x30
    if b >= 0x41 and b <= 0x46:
        return Int(b) - 0x37
    if b >= 0x61 and b <= 0x66:
        return Int(b) - 0x57
    return -1


def _b64_value(b: UInt8) -> Int:
    if b >= 0x41 and b <= 0x5A:
        return Int(b) - 0x41
    if b >= 0x61 and b <= 0x7A:
        return Int(b) - 0x61 + 26
    if b >= 0x30 and b <= 0x39:
        return Int(b) - 0x30 + 52
    if b == 0x2B or b == 0x2D:
        return 62
    if b == 0x2F or b == 0x5F:
        return 63
    return -1

def _decode_base64(bytes: Span[UInt8, _], mut result: List[UInt8]):
    var count = 0
    var acc = 0
    for i in range(len(bytes)):
        var b = bytes[i]
        if b == 0x3D:
            break
        var v = _b64_value(b)
        if v < 0:
            continue
        acc = (acc << 6) | v
        count += 1
        if count == 4:
            result.append(UInt8((acc >> 16) & 0xFF))
            result.append(UInt8((acc >> 8) & 0xFF))
            result.append(UInt8(acc & 0xFF))
            count = 0
            acc = 0
    if count == 2:
        result.append(UInt8((acc >> 4) & 0xFF))
    elif count == 3:
        result.append(UInt8((acc >> 10) & 0xFF))
        result.append(UInt8((acc >> 2) & 0xFF))


def _append_utf16le(cp: Int, mut result: List[UInt8]):
    if cp <= 0xFFFF:
        result.append(UInt8(cp & 0xFF))
        result.append(UInt8((cp >> 8) & 0xFF))
    else:
        var v = cp - 0x10000
        var hi = 0xD800 + (v >> 10)
        var lo = 0xDC00 + (v & 0x3FF)
        result.append(UInt8(hi & 0xFF))
        result.append(UInt8((hi >> 8) & 0xFF))
        result.append(UInt8(lo & 0xFF))
        result.append(UInt8((lo >> 8) & 0xFF))


def _emit_scalar(cp: Int, to_label: String, mut result: List[UInt8]):
    if to_label == "utf8":
        append_utf8(cp, result)
    elif to_label == "utf16le":
        _append_utf16le(cp, result)
    elif to_label == "ascii":
        if cp <= 0x7F:
            result.append(UInt8(cp))
        else:
            result.append(UInt8(0x3F))
    else:
        if cp <= 0xFF:
            result.append(UInt8(cp))
        else:
            result.append(UInt8(0x3F))


def _is_transcode_encoding(label: String) -> Bool:
    return label == "utf8" or label == "utf16le" or label == "ascii" or label == "latin1"


def _convert_utf8(data: Span[UInt8, _], dest: String, mut result: List[UInt8]) raises:
    var i = 0
    while i < len(data):
        var width = utf8_width(data, i)
        if width > 0:
            _emit_scalar(utf8_value(data, i, width), dest, result)
            i += width
        elif dest == "utf16le":
            raise Error("U_INVALID_CHAR_FOUND: invalid UTF-8 source")
        else:
            _emit_scalar(0xFFFD, dest, result)
            i += -width if width < 0 else len(data) - i


def _convert_utf16(data: Span[UInt8, _], dest: String, mut result: List[UInt8]) raises:
    var i = 0
    while i + 1 < len(data):
        var width = utf16_width(data, i)
        if width > 0:
            _emit_scalar(utf16_value(data, i, width), dest, result)
            i += width
        elif dest == "utf8":
            raise Error("U_INVALID_CHAR_FOUND: invalid UTF-16LE source")
        else:
            _emit_scalar(0xFFFD, dest, result)
            i += 2
    if i != len(data):
        if dest == "utf16le":
            _append_utf16le(0xFFFD, result)
        elif dest == "utf8" and i == 0:
            raise Error("U_INVALID_CHAR_FOUND: incomplete UTF-16LE source")


def transcodeBytes(data: Span[UInt8, _], source: String, destination: String) raises -> List[UInt8]:
    if len(data) == 0:
        return List[UInt8]()
    var origin = _name(source)
    var dest = _name(destination)
    if not _is_transcode_encoding(origin) or not _is_transcode_encoding(dest):
        raise Error("U_ILLEGAL_ARGUMENT_ERROR: unsupported transcoding")
    var result = List[UInt8](capacity=len(data) * (2 if dest == "utf16le" else 1))
    if origin == "utf8":
        _convert_utf8(data, dest, result)
    elif origin == "utf16le":
        _convert_utf16(data, dest, result)
    else:
        var ascii = origin == "ascii" and dest != "utf16le"
        for byte in data:
            _emit_scalar(0xFFFD if ascii and byte >= 128 else Int(byte), dest, result)
    return result^


def encodeText(text: String, encoding: String) -> List[UInt8]:
    var data = text.as_bytes()
    var size = len(data)
    var capacity = size // 2 if encoding == "hex" else size
    var result = List[UInt8](capacity=capacity)
    if encoding == "utf8":
        result.extend(data)
    elif encoding == "utf16le" or encoding == "ascii" or encoding == "latin1":
        var wide = encoding == "utf16le"
        var i = 0
        # The source String already guarantees valid UTF-8.
        while i < size:
            var width = utf8_width(data, i)
            var cp = utf8_value(data, i, width)
            if wide:
                _append_utf16le(cp, result)
            else:
                result.append(UInt8(cp & 255))
            i += width
    elif encoding == "hex":
        for i in range(0, size - 1, 2):
            var hi = _hex_nibble(data[i])
            var lo = _hex_nibble(data[i + 1])
            if hi < 0 or lo < 0:
                break
            result.append(UInt8((hi << 4) | lo))
    else:
        _decode_base64(data, result)
    return result^


def isAsciiBytes(data: Span[UInt8, _]) -> Bool:
    for byte in data:
        if byte > 0x7F:
            return False
    return True


def isUtf8Bytes(data: Span[UInt8, _]) -> Bool:
    var i = 0
    while i < len(data):
        var width = utf8_width(data, i)
        if width <= 0:
            return False
        i += width
    return True
