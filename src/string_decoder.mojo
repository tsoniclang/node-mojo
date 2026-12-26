from .text.base64 import encode64
from .text.bytes import append_utf8, hexadecimal, utf8_width, utf16_width, utf16_value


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
    if encoding == "base64" or encoding == "base64url":
        return encode64(data, encoding == "base64url", final, result)
    var i = 0
    var utf8 = encoding == "utf8"
    while i < len(data):
        var width = _next(data, i, utf8, final, result)
        if width == 0:
            break
        i += width
    return i


# Only the last three bytes can begin an incomplete UTF-8 scalar.
def _complete(data: Span[UInt8, _]) -> Int:
    for offset in range(1, min(3, len(data)) + 1):
        var start = len(data) - offset
        if (data[start] & 0xC0) != 0x80:
            if utf8_width(data, start) == 0:
                return start
            break
    return len(data)


struct NativeDecoder(Movable):
    var encoding: String
    var carry: Array[UInt8, 4]
    var count: Int

    def __init__(out self, encoding: String):
        self.encoding = encoding
        self.carry = Array[UInt8, 4](fill=0)
        self.count = 0

    def _save(mut self, rest: Span[UInt8, _]):
        self.count = len(rest)
        for i in range(self.count):
            self.carry[i] = rest[i]

    def read(mut self, data: Span[UInt8, _], final: Bool) -> String:
        if self.encoding == "hex":
            return hexadecimal(data)
        if self.encoding == "utf8" and self.count == 0:
            var stop = len(data) if final else _complete(data)
            try:
                var text = String(from_utf8=data[:stop])
                self._save(data[stop:])
                return text^
            except:
                # The scalar path replaces each malformed sequence separately.
                pass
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
        self._save(data[i:])
        return String(unsafe_from_utf8=result)
