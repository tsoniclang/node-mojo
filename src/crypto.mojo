# Digests by libcrypto of OpenSSL 3, random values by the kernel.
from std.ffi import OwnedDLHandle, external_call

from .syserror import EINTR, errno, failure, terminated

# `RTLD_NOW | RTLD_NODELETE`: the library stays loaded, so the next call finds it at once.
comptime LOAD_AND_KEEP = 2 | 4096


def hexadecimal(bytes: Span[UInt8, _]) -> String:
    var digits = "0123456789abcdef".as_bytes()
    var result = String(unsafe_uninit_length=2 * len(bytes))
    var to = result.unsafe_ptr_mut()
    for index in range(len(bytes)):
        to.unsafe_offset(2 * index)[] = digits[Int(bytes[index] >> 4)]
        to.unsafe_offset(2 * index + 1)[] = digits[Int(bytes[index] & 15)]
    return result^


def digestBytes(algorithm: String, data: Span[UInt8, _]) raises -> String:
    var library = OwnedDLHandle("libcrypto.so.3", LOAD_AND_KEEP)
    var name = terminated(algorithm)
    var find = library.get_function[Int]("EVP_get_digestbyname")
    var digest = library.get_function[Int32]("EVP_Digest")
    var kind = find(name.unsafe_ptr())
    var out = Array[UInt8, 64](fill=0)
    var size = UInt32(0)
    if kind == 0 or digest(data.unsafe_ptr(), len(data), out.unsafe_ptr(), Pointer(to=size), kind, Int(0)) != 1:
        raise Error("ERR_OSSL_EVP_UNSUPPORTED: libcrypto refuses the algorithm " + algorithm)
    return hexadecimal(Span(out)[0 : Int(size)])


def digestText(algorithm: String, data: String) raises -> String:
    return digestBytes(algorithm, data.as_bytes())


def fill_random(to: Span[mut=True, UInt8, _]) raises:
    var done = 0
    while done < len(to):
        var found = external_call["getrandom", Int](to.unsafe_ptr().unsafe_offset(done), len(to) - done, UInt32(0))
        if found >= 0:
            done += found
        else:
            var code = errno()
            if code != EINTR:
                raise failure("getrandom", code)


def randomList(count: UInt32) raises -> List[UInt8]:
    var result = List[UInt8]()
    result.resize(unsafe_uninit_length=Int(count))
    fill_random(Span(result))
    return result^


def uuidText() raises -> String:
    var bytes = Array[UInt8, 16](fill=0)
    fill_random(Span(bytes))
    bytes[6] = (bytes[6] & 0x0F) | 0x40
    bytes[8] = (bytes[8] & 0x3F) | 0x80
    var hex = hexadecimal(Span(bytes))
    var all = hex.as_bytes()
    var result = List[UInt8](capacity=36)
    for index in range(32):
        if index == 8 or index == 12 or index == 16 or index == 20:
            result.append(UInt8(ord("-")))
        result.append(all[index])
    return String(from_utf8_lossy=result)
