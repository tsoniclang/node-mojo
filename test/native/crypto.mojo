# The cases of node:crypto, through the native functions that crypto.ts calls.
from check import check, section
from tsonic_native.node_mojo.crypto.native import createHmacNative, hmacUpdateNative, hmacDigestTextNative
from tsonic_native.node_mojo.crypto.native import CryptoState, digestBytes, digestText, randomList, uuidText


def main() raises:
    section("crypto/md5-abc")
    print(digestText("md5", "abc"))
    section("crypto/md5-empty")
    print(digestText("md5", ""))
    section("crypto/sha256/abc")
    print(digestText("sha256", "abc"))
    section("crypto/sha256/empty")
    print(digestText("sha256", ""))
    section("crypto/sha256/bytes")
    var bytes: List[UInt8] = [97, 98, 99]
    print(digestBytes("sha256", Span(bytes)))
    section("crypto/random")
    var pool = CryptoState()
    var first = uuidText(pool)
    print("true" if len(randomList(16)) == 16 else "false")
    print("true" if first.byte_length() > 0 else "false")
    print("true" if first != uuidText(pool) else "false")

    section("own")
    check("sha1", digestText("sha1", "abc") == "a9993e364706816aba3e25717850c26c9cd0d89d")
    check("sha384", digestText("sha384", "").byte_length() == 96)
    check("sha512", digestText("sha512", "abc").startswith("ddaf35a193617aba"))
    check("random-none", len(randomList(0)) == 0)
    check("random-large", len(randomList(1000000)) == 1000000)
    var id = uuidText(pool)
    var text = id.as_bytes()
    check("uuid-form", len(text) == 36 and text[8] == UInt8(ord("-")) and text[13] == UInt8(ord("-")) and text[14] == UInt8(ord("4")))
    check("uuid-variant", text[19] == UInt8(ord("8")) or text[19] == UInt8(ord("9")) or text[19] == UInt8(ord("a")) or text[19] == UInt8(ord("b")))
    for i in range(125):
        _ = uuidText(pool)
    check("block-consumed", pool.next == 2048)
    var fresh = uuidText(pool)
    check("block-refilled", pool.next == 16 and fresh != first)

    var empty = List[UInt8]()
    var mac = createHmacNative(pool, "sha256", Span(empty))
    hmacUpdateNative(mac, "abc".as_bytes())
    var code = hmacDigestTextNative(mac, "hex")
    check("empty-key", code == "fd7adb152c05ef80dccf50a1fa4c05d5a3ec6da95575fc312ae7c5d091836351")
    check("final-twice", hmacDigestTextNative(mac, "hex") == "")
