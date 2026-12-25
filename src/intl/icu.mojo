# This ICU installation owns every versioned symbol of one service.
from std.memory import ArcPointer
from std.ffi import OwnedDLHandle, RTLD


struct ICU(Movable):
    var library: OwnedDLHandle
    var suffix: String

    def __init__(out self, version: Int) raises:
        self.library = OwnedDLHandle(String("libicuuc.so.", version), RTLD.NOW | RTLD.NODELETE)
        self.suffix = String("_", version)


def load_icu() raises -> ICU:
    for version in range(78, 73, -1):
        try:
            return ICU(version)
        except:
            continue
    raise Error("ERR_ICU_MISSING: domain conversion requires libicuuc.so.74 through .78 (conda package icu)")


struct International(Movable):
    var uc: ICU
    var data: OwnedDLHandle

    def __init__(out self, version: Int) raises:
        self.uc = ICU(version)
        self.data = OwnedDLHandle(String("libicui18n.so.", version), RTLD.NOW | RTLD.NODELETE)


def load_intl() raises -> International:
    for version in range(78, 73, -1):
        try:
            return International(version)
        except:
            continue
    raise Error("ERR_ICU_MISSING: Intl requires matching libicuuc.so and libicui18n.so versions 74 through 78")


@fieldwise_init
struct NativeIntl(ImplicitlyCopyable, Identifiable):
    var data: ArcPointer[International]

    def __is__(self, other: Self) -> Bool:
        return self.data is other.data

    def get(self) -> ref[origin_of(self.data[])] International:
        return self.data[]


struct Services(Defaultable, Movable):
    var loaded: Optional[NativeIntl]

    def __init__(out self):
        self.loaded = None


def intl(mut services: Services) raises -> NativeIntl:
    if not services.loaded:
        services.loaded = NativeIntl(ArcPointer(load_intl()))
    return services.loaded.value()


def invalid(text: String) -> Error:
    return Error("ERR_INVALID_ARG_VALUE: " + text)


def checked(status: Int32, name: String) raises:
    if status > 0:
        raise invalid(String(name, " (ICU ", status, ")"))


def size_for(status: Int32, count: Int32, name: String) raises -> Int:
    if status != 15:  # Preflight normally produces U_BUFFER_OVERFLOW_ERROR.
        checked(status, name)
    if count < 0 or count == 2147483647:
        raise Error("ERR_OUT_OF_RANGE: ICU output length")
    return Int(count) + 1


def bytes_for(text: String) raises -> Int32:
    if text.byte_length() > 2147483647:
        raise Error("ERR_OUT_OF_RANGE: ICU input length")
    return Int32(text.byte_length())


def terminated(text: String) raises -> String:
    if "\0" in text:
        raise invalid("A locale identifier cannot contain a zero byte")
    return text + "\0"


def utf16(uc: ICU, text: String) raises -> List[UInt16]:
    var convert = uc.library.get_function[Int]("u_strFromUTF8" + uc.suffix)
    var count = Int32(0)
    var status = Int32(0)
    var length = bytes_for(text)
    _ = convert(Int(0), Int32(0), Pointer(to=count), text.as_bytes().unsafe_ptr(), length, Pointer(to=status))
    var buffer = List[UInt16](length=size_for(status, count, "UTF-16"), fill=0)
    status = 0
    _ = convert(buffer.unsafe_ptr(), Int32(len(buffer)), Pointer(to=count),
                text.as_bytes().unsafe_ptr(), length, Pointer(to=status))
    checked(status, "UTF-16")
    buffer.resize(Int(count), 0)
    return buffer^


def utf8(uc: ICU, units: Span[UInt16, _]) raises -> String:
    var convert = uc.library.get_function[Int]("u_strToUTF8" + uc.suffix)
    var count = Int32(0)
    var status = Int32(0)
    _ = convert(Int(0), Int32(0), Pointer(to=count), units.unsafe_ptr(), Int32(len(units)), Pointer(to=status))
    var buffer = String()
    buffer.resize(size_for(status, count, "UTF-8"))
    status = 0
    _ = convert(buffer.unsafe_ptr_mut(), Int32(buffer.byte_length()), Pointer(to=count),
                units.unsafe_ptr(), Int32(len(units)), Pointer(to=status))
    checked(status, "UTF-8")
    buffer.resize(Int(count))
    return buffer^


@fieldwise_init
struct Formatter(Movable):
    var service: NativeIntl
    var address: Int
    var release: String

    def __deinit__(deinit self):
        from std.os import abort
        try:
            self._close()
        except:
            # The same symbol was checked before allocation.
            abort()

    def _close(self) raises:
        ref service = self.service.get()
        var close = service.data.get_function[NoneType](self.release + service.uc.suffix)
        close(self.address)


def prepare(service: International, release: String) raises:
    _ = service.data.get_function[NoneType](release + service.uc.suffix)
