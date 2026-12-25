from .text.bytes import append_utf8, hexadecimal, utf8_width, utf16_width, utf16_value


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


# Consume one sequence, or leave an incomplete suffix for the next call.
def _next(data: Span[UInt8, _], i: Int, utf8: Bool, final: Bool, mut result: List[UInt8]) -> Int:
    var width = utf8_width(data, i) if utf8 else utf16_width(data, i)
    if width == 0:
        if not final:
            return 0
        if utf8 or len(data) - i > 1:
            append_utf8(0xFFFD, result)
        return len(data) - i
    if width < 0:
        append_utf8(0xFFFD, result)
        return -width
    if utf8:
        for pos in range(i, i + width):
            result.append(data[pos])
    else:
        append_utf8(utf16_value(data, i, width), result)
    return width


def _consume(encoding: String, data: Span[UInt8, _], final: Bool, mut result: List[UInt8]) -> Int:
    var i = 0
    if encoding == "base64" or encoding == "base64url":
        var url = encoding == "base64url"
        while i + 2 < len(data):
            _group(data, i, url, result)
            i += 3
        if final and i < len(data):
            _group(data, i, url, result)
            return len(data)
    else:
        var utf8 = encoding == "utf8"
        while i < len(data):
            var width = _next(data, i, utf8, final, result)
            if width == 0:
                break
            i += width
    return i


struct NativeDecoder(Movable):
    var encoding: String
    var carry: Array[UInt8, 4]
    var count: Int

    def __init__(out self, encoding: String):
        self.encoding = encoding
        self.carry = Array[UInt8, 4](fill=0)
        self.count = 0

    def read(mut self, data: Span[UInt8, _], final: Bool) -> String:
        if self.encoding == "hex":
            return hexadecimal(data)
        var result = List[UInt8](capacity=len(data) + self.count)
        if self.encoding == "ascii" or self.encoding == "latin1":
            var mask = 127 if self.encoding == "ascii" else 255
            for byte in data:
                append_utf8(Int(byte) & mask, result)
            return String(unsafe_from_utf8=result)

        var i = 0
        while self.count:
            # Read ahead at most one group. Leave unused input in the caller's slice.
            var old = self.count
            var length = min(4, old + len(data))
            for j in range(old, length):
                self.carry[j] = data[j - old]
            var end = final and length == old + len(data)
            var used = _consume(self.encoding, Span(self.carry)[:length], end, result)
            if used == 0:
                self.count = length
                return String(unsafe_from_utf8=result)
            if used >= old:
                i = used - old
                break
            # A malformed surrogate can leave one saved byte of the next pair.
            for j in range(used, old):
                self.carry[j - used] = self.carry[j]
            self.count = old - used
        i += _consume(self.encoding, data[i:], final, result)
        self.count = len(data) - i
        for pos in range(self.count):
            self.carry[pos] = data[i + pos]
        return String(unsafe_from_utf8=result)
