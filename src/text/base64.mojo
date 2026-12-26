def _group(data: Span[UInt8, _], i: Int, url: Bool, mut result: List[UInt8]):
    var digits = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/".as_bytes()
    if url:
        digits = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_".as_bytes()
    var a = Int(data[i])
    var b = Int(data[i + 1]) if i + 1 < len(data) else 0
    var c = Int(data[i + 2]) if i + 2 < len(data) else 0
    result.append(digits[a >> 2])
    result.append(digits[((a & 3) << 4) | (b >> 4)])
    if i + 1 < len(data):
        result.append(digits[((b & 15) << 2) | (c >> 6)])
    elif not url:
        result.append(61)
    if i + 2 < len(data):
        result.append(digits[c & 63])
    elif not url:
        result.append(61)


def encode64(data: Span[UInt8, _], url: Bool, final: Bool, mut result: List[UInt8]) -> Int:
    var pos = 0
    while pos + 2 < len(data):
        _group(data, pos, url, result)
        pos += 3
    if final and pos != len(data):
        _group(data, pos, url, result)
        pos = len(data)
    return pos


comptime _WEB = 0
comptime _KEY = 1
comptime _BUFFER = 2


def _digit[mode: Int](byte: UInt8) -> Int:
    if byte >= 65 and byte <= 90:
        return Int(byte) - 65
    if byte >= 97 and byte <= 122:
        return Int(byte) - 71
    if byte >= 48 and byte <= 57:
        return Int(byte) + 4
    if (mode != _KEY and byte == 43) or (mode != _WEB and byte == 45):
        return 62
    if (mode != _KEY and byte == 47) or (mode != _WEB and byte == 95):
        return 63
    return -1


def _decode[mode: Int](data: Span[UInt8, _], mut result: List[UInt8]) -> Bool:
    var bits = 0
    var pending = 0
    var padding = 0
    for byte in data:
        if mode == _WEB and (byte == 9 or byte == 10 or byte == 12 or byte == 13 or byte == 32):
            continue
        if byte == 61:
            if mode == _BUFFER:
                break
            if mode == _KEY or padding == 2:
                return False
            padding += 1
            continue
        var value = _digit[mode](byte)
        if value < 0 or padding != 0:
            if mode == _BUFFER:
                continue
            return False
        pending = (pending << 6) | value
        bits += 6
        if bits >= 8:
            bits -= 8
            result.append(UInt8(pending >> bits))
            pending &= (1 << bits) - 1
    if mode == _BUFFER:
        return True
    if bits == 6 or (padding != 0 and bits != 2 * padding):
        return False
    return mode != _KEY or pending == 0


def decode_buffer(data: Span[UInt8, _], mut result: List[UInt8]):
    _ = _decode[_BUFFER](data, result)


def encodeBytes(data: Span[UInt8, _], url: Bool) -> String:
    var output = List[UInt8](capacity=((len(data) + 2) // 3) * 4)
    _ = encode64(data, url, True, output)
    return String(unsafe_from_utf8=output)


def decodeText(text: String, url: Bool) -> Optional[List[UInt8]]:
    var output = List[UInt8](capacity=(text.byte_length() * 3) // 4)
    if url:
        if not _decode[_KEY](text.as_bytes(), output):
            return None
    elif not _decode[_WEB](text.as_bytes(), output):
        return None
    return output^
