from std.ffi import OwnedDLHandle
from ..system.openssl import OpenSSL, clear_errors, take_error
from ..system.errors import terminated
from ..text.cstring import copied


def digest_type(lib: OwnedDLHandle, name: String) raises -> Int:
    var label = terminated(name)
    var lookup = lib.get_function[Int]("EVP_get_digestbyname")
    clear_errors(lib)
    var md = lookup(label.unsafe_ptr())
    if not md:
        _ = take_error(lib)
        raise Error("ERR_CRYPTO_INVALID_DIGEST: " + name)
    return md


comptime Raw = Pointer[NoneType, MutUnsafeUntrackedOrigin]


struct _Name(TrivialRegisterPassable):
    var kind: Int32
    var alias_name: Int32
    var name: Int
    var data: Int


def _collect(item: Raw, state: Raw) abi(.c):
    var names = state.unsafe_bitcast[List[String]]()
    names[].append(copied(item.unsafe_bitcast[_Name]()[].name))


def names(hashes: Bool) raises -> List[String]:
    var owner = OpenSSL()
    ref lib = owner.crypto()
    var initialize = lib.get_function[Int32]("OPENSSL_init_crypto")
    var visit = lib.get_function[NoneType]("OBJ_NAME_do_all_sorted")
    if initialize(UInt64(0x0C), Int(0)) != 1:
        raise Error("ERR_CRYPTO_OPERATION_FAILED: Algorithm registration failed")
    var labels = List[String]()
    visit(Int32(1 if hashes else 2), _collect, Pointer(to=labels))
    var fetch = lib.get_function[Int]("EVP_MD_fetch" if hashes else "EVP_CIPHER_fetch")
    var free = lib.get_function[NoneType]("EVP_MD_free" if hashes else "EVP_CIPHER_free")
    var result = List[String]()
    for label in labels:
        var text = label + "\0"
        var kind = fetch(Int(0), text.as_bytes().unsafe_ptr(), Int(0))
        if kind:
            free(kind)
            result.append(label.copy())
        else:
            clear_errors(lib)
    return result^
