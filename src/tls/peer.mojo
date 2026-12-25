from std.ffi import OwnedDLHandle
from ..network.openssl import clear_errors
from ..text.cstring import copied


def _text(address: Int, length: Int32) raises -> String:
    if length == 0:
        return ""
    if not address or length < 0:
        raise Error("ERR_TLS_CERTIFICATE: Invalid attribute")
    var bytes = Pointer[UInt8, ImmUnsafeAnyOrigin](unsafe_from_address=address)
    return String(from_utf8_lossy=Span[UInt8, ImmUnsafeAnyOrigin](unsafe_ptr=bytes, length=Int(length)))


def _quoted(text: String, alternative: Bool = False) -> String:
    var result = List[UInt8](capacity=text.byte_length() + 2)
    result.append(34)
    var hex = "0123456789abcdef".as_bytes()
    for value in text.as_bytes():
        if value == 34 or value == 92:
            result.append(92)
            result.append(value)
        elif value < 32 or (alternative and (value == 44 or value == 127)):
            result.extend("\\u00".as_bytes())
            result.append(hex[Int(value >> 4)])
            result.append(hex[Int(value & 15)])
        else:
            result.append(value)
    result.append(34)
    if alternative and len(result) == text.byte_length() + 2:
        return text.copy()
    return String(unsafe_from_utf8=result)


def _attribute(lib: OwnedDLHandle, entry: Int) raises -> String:
    var release = lib.get_function[NoneType]("CRYPTO_free")
    var data = lib.get_function[Int]("X509_NAME_ENTRY_get_data")
    var utf8 = lib.get_function[Int32]("ASN1_STRING_to_UTF8")
    var address = 0
    var length = utf8(Pointer(to=address), data(entry))
    try:
        return _quoted(_text(address, length))
    finally:
        if address:
            release(address, Int(0), Int32(0))


def _key(lib: OwnedDLHandle, obj: Int) raises -> String:
    var number = lib.get_function[Int32]("OBJ_obj2nid")
    var short = lib.get_function[Int]("OBJ_nid2sn")
    var id = number(obj)
    if id:
        var name = short(id)
        if name:
            return copied(name)
    var convert = lib.get_function[Int32]("OBJ_obj2txt")
    var needed = convert(Int(0), Int32(0), obj, Int32(1))
    if needed <= 0 or needed == 2147483647:
        raise Error("ERR_TLS_CERTIFICATE: Missing attribute identifier")
    var result = List[UInt8](length=Int(needed) + 1, fill=0)
    if convert(result.unsafe_ptr(), needed + 1, obj, Int32(1)) != needed:
        raise Error("ERR_TLS_CERTIFICATE: Invalid attribute identifier")
    return String(from_utf8_lossy=Span(result)[:Int(needed)])


def _name(lib: OwnedDLHandle, source: Int) raises -> String:
    var count = lib.get_function[Int32]("X509_NAME_entry_count")
    var get = lib.get_function[Int]("X509_NAME_get_entry")
    var obj = lib.get_function[Int]("X509_NAME_ENTRY_get_object")
    var groups = Dict[String, List[String]]()
    for i in range(Int(count(source))):
        var entry = get(source, Int32(i))
        var key = _key(lib, obj(entry))
        if key not in groups:
            groups[key] = List[String]()
        groups[key].append(_attribute(lib, entry))
    var result = String("{")
    for key in groups:
        if result != "{":
            result += ","
        result += _quoted(key) + ":"
        ref group = groups[key]
        if len(group) == 1:
            result += group[0]
        else:
            result += "["
            for i in range(len(group)):
                if i:
                    result += ","
                result += group[i]
            result += "]"
    return result + "}"


# A print operation writes into a local memory BIO. No reference to the
# certificate or to the BIO's internal bytes leaves this function.
def _print(lib: OwnedDLHandle, operation: String, value: Int) raises -> String:
    var release = lib.get_function[Int32]("BIO_free")
    var render = lib.get_function[Int32](operation)
    var memory = lib.get_function[Int]("BIO_s_mem")
    var create = lib.get_function[Int]("BIO_new")
    var control = lib.get_function[Int]("BIO_ctrl")
    var bio = create(memory())
    if not bio:
        raise Error("ERR_TLS_CERTIFICATE: BIO_new")
    try:
        if render(bio, value) != 1:
            raise Error(String("ERR_TLS_CERTIFICATE: ", operation))
        var address = 0
        var size = control(bio, Int32(3), Int(0), Pointer(to=address))
        if size < 0 or size > 2147483647:
            raise Error("ERR_TLS_CERTIFICATE: Invalid field size")
        return _text(address, Int32(size))
    finally:
        _ = release(bio)


def _label(lib: OwnedDLHandle, entry: Int) raises -> String:
    var get = lib.get_function[Int]("GENERAL_NAME_get0_value")
    var kind = Int32(-1)
    var value = get(entry, Pointer(to=kind))
    if kind == 1 or kind == 2 or kind == 6:
        var count = lib.get_function[Int32]("ASN1_STRING_length")
        var data = lib.get_function[Int]("ASN1_STRING_get0_data")
        var label = String("email:" if kind == 1 else "DNS:" if kind == 2 else "URI:")
        return label + _quoted(_text(data(value), count(value)), True)
    var text = _print(lib, "GENERAL_NAME_print", entry)
    if kind == 7:
        return text^
    return _quoted(text, True)


def _names(lib: OwnedDLHandle, cert: Int) raises -> String:
    var free = lib.get_function[NoneType]("GENERAL_NAMES_free")
    var read = lib.get_function[Int]("X509_get_ext_d2i")
    var count = lib.get_function[Int32]("OPENSSL_sk_num")
    var get = lib.get_function[Int]("OPENSSL_sk_value")
    var critical = Int32(0)
    var names = read(cert, Int32(85), Pointer(to=critical), Int(0))
    if not names:
        if critical != -1:
            raise Error("ERR_TLS_CERTIFICATE: Malformed alternative names")
        return ""
    try:
        var result = String()
        for i in range(Int(count(names))):
            if i:
                result += ", "
            result += _label(lib, get(names, Int32(i)))
        return result^
    finally:
        free(names)


def _fingerprint(lib: OwnedDLHandle, cert: Int) raises -> String:
    var digest = lib.get_function[Int32]("X509_digest")
    var sha = lib.get_function[Int]("EVP_sha256")
    var data = Array[UInt8, 64](fill=0)
    var written = UInt32(0)
    if digest(cert, sha(), data.unsafe_ptr(), Pointer(to=written)) != 1 or written != 32:
        raise Error("ERR_TLS_CERTIFICATE: X509_digest")
    var digits = "0123456789ABCDEF".as_bytes()
    var result = List[UInt8](capacity=95)
    for i in range(32):
        if i:
            result.append(58)
        result.append(digits[Int(data[i] >> 4)])
        result.append(digits[Int(data[i] & 15)])
    return String(unsafe_from_utf8=result)


def certificate(lib: OwnedDLHandle, cert: Int) raises -> List[String]:
    clear_errors(lib)
    var subject = lib.get_function[Int]("X509_get_subject_name")
    var issuer = lib.get_function[Int]("X509_get_issuer_name")
    var start = lib.get_function[Int]("X509_get0_notBefore")
    var end = lib.get_function[Int]("X509_get0_notAfter")
    return [
        _name(lib, subject(cert)), _name(lib, issuer(cert)), _names(lib, cert),
        _print(lib, "ASN1_TIME_print", start(cert)), _print(lib, "ASN1_TIME_print", end(cert)),
        _fingerprint(lib, cert),
    ]
