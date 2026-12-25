from check import check, section
from tsonic_native.node_mojo.buffer import (
    byteLengthText, encodeText, isUtf8Bytes, transcodeBytes,
)
from tsonic_native.node_mojo.string_decoder import NativeDecoder


def encoded(text: String, label: String, expected: List[UInt8]):
    check(label, encodeText(text, label) == expected)
    check("byte length " + label, byteLengthText(text, label) == UInt32(len(expected)))


def convert(data: List[UInt8], source: String, destination: String, expected: List[UInt8]) raises:
    var value = transcodeBytes(Span(data), source, destination)
    check(source + " to " + destination, value == expected)


def invalid(data: List[UInt8], source: String, destination: String):
    try:
        _ = transcodeBytes(Span(data), source, destination)
        check("accepted malformed " + source, False)
    except error:
        check("invalid " + source, String(error).startswith("U_INVALID_CHAR_FOUND"))


def splits(label: String, bytes: List[UInt8], expected: String):
    var decoder = NativeDecoder(label)
    var data = Span(bytes)
    # Reuse one decoder. Each end must forget all earlier input.
    for i in range(len(data) + 1):
        for j in range(i, len(data) + 1):
            var first = decoder.read(data[:i], False)
            var second = decoder.read(data[i:j], False)
            var last = decoder.read(data[j:], True)
            check(label + " split " + String(i) + "/" + String(j), first + second + last == expected)
            check("empty end", decoder.read(data[:0], True) == "")


def main() raises:
    section("own")
    encoded("😀", "utf8", [240, 159, 152, 128])
    encoded("😀", "utf16le", [61, 216, 0, 222])
    encoded("è😀", "ascii", [232, 0])
    encoded("è😀", "latin1", [232, 0])
    encoded("FbFF", "hex", [251, 255])
    encoded("+/8=", "base64", [251, 255])
    encoded("-_8", "base64url", [251, 255])
    var mixed: List[UInt8] = [251, 255]
    check("mixed base64", encodeText(" +!_8=sentinel", "base64") == mixed)
    check("mixed base64url", encodeText("- /8=sentinel", "base64url") == mixed)
    check("incomplete sextet", len(encodeText("Z", "base64")) == 0)
    var prefix: List[UInt8] = [97]
    check("invalid hex", encodeText("610Z78", "hex") == prefix)
    var bytes: List[UInt8] = [255, 226, 130, 172, 255]
    check("offset", isUtf8Bytes(Span(bytes)[1:4]) and not isUtf8Bytes(Span(bytes)[1:3]))
    convert([255, 128], "ascii", "utf16le", [255, 0, 128, 0])
    convert([194, 169], "utf-8", "binary", [169])
    convert([128], "utf8", "utf8", [239, 191, 189])
    convert([97, 0, 120], "utf16le", "utf8", [97])
    convert([97, 0, 120], "utf16le", "ucs2", [97, 0, 253, 255])
    convert([0, 216], "ucs-2", "ascii", [63])
    invalid([226, 130, 255], "utf8", "utf16le")
    invalid([0, 216], "utf16le", "utf8")
    splits("utf8", [226, 130, 172, 240, 159, 152, 128], "€😀")
    splits("utf8", [226, 130, 97, 226], "�a�")
    splits("utf8", [240, 128, 128, 128, 237, 160, 128], "�������")
    splits("utf16le", [61, 216, 0, 222, 97, 0, 98], "😀a")
    splits("utf16le", [0, 216, 61, 216, 0, 222], "�😀")
    splits("utf16le", [0, 216, 65, 0, 0, 220, 5], "�A�")
    splits("utf16le", [61, 216, 0], "�")
    splits("latin1", [232, 240], "èð")
    splits("ascii", [232, 240], "hp")
    splits("hex", [251, 255, 0, 226], "fbff00e2")
    splits("base64", [251, 255, 0, 226], "+/8A4g==")
    splits("base64", [251, 255], "+/8=")
    splits("base64url", [251, 255, 0, 226], "-_8A4g")
    splits("base64url", [251, 255], "-_8")
