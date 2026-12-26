# Versioned symbols of one ICU installation.
from std.memory import ArcPointer
from std.ffi import OwnedDLHandle, RTLD
from ..system.libraries import icuuc, icui18n


struct ICU(ImplicitlyCopyable, Identifiable):
    var library: ArcPointer[OwnedDLHandle]
    var suffix: String
    var major: Int

    def __init__(out self, var library: OwnedDLHandle, major: Int) raises:
        var suffix = String("_", major)
        try:
            _ = library.get_function[NoneType]("u_getVersion" + suffix)
        except:
            raise Error(String("ERR_ICU_MISSING: ", icuuc(major), " has no u_getVersion", suffix))
        self.library = ArcPointer(library^)
        self.suffix = suffix^
        self.major = major

    def __is__(self, other: Self) -> Bool:
        return self.library is other.library


def load_icu(high: Int) raises -> Optional[ICU]:
    for major in range(high, 73, -1):
        var library: OwnedDLHandle
        try:
            library = OwnedDLHandle(icuuc(major), RTLD.NOW | RTLD.NODELETE)
        except:
            continue
        return ICU(library^, major)
    return None


struct International(Movable):
    var uc: ICU
    var data: OwnedDLHandle

    def __init__(out self, uc: ICU, var data: OwnedDLHandle) raises:
        try:
            _ = data.get_function[NoneType]("ucol_open" + uc.suffix)
        except:
            raise Error(String("ERR_ICU_MISSING: ", icui18n(uc.major), " has no ucol_open", uc.suffix))
        self.uc = uc.copy()
        self.data = data^


@fieldwise_init
struct NativeIntl(ImplicitlyCopyable, Identifiable):
    var data: ArcPointer[International]

    def __is__(self, other: Self) -> Bool:
        return self.data is other.data

    def get(self) -> ref[origin_of(self.data[])] International:
        return self.data[]


struct Services(Defaultable, Movable):
    var selected: Optional[ICU]
    var loaded: Optional[NativeIntl]

    def __init__(out self):
        self.selected = None
        self.loaded = None


def common(mut services: Services) raises -> ICU:
    if not services.selected:
        services.selected = load_icu(99)
        if not services.selected:
            raise Error(String("ERR_ICU_MISSING: ", icuuc(74), " or later is required"))
    return services.selected.value().copy()


def intl(mut services: Services) raises -> NativeIntl:
    if services.loaded:
        return services.loaded.value()
    var uc = common(services)
    while True:
        var data: OwnedDLHandle
        try:
            data = OwnedDLHandle(icui18n(uc.major), RTLD.NOW | RTLD.NODELETE)
        except:
            var lower = load_icu(uc.major - 1)
            if not lower:
                raise Error(String(
                    "ERR_ICU_MISSING: Intl requires matching ", icuuc(74), " and ", icui18n(74), " or later"
                ))
            uc = lower.take()
            continue
        var loaded = NativeIntl(ArcPointer(International(uc, data^)))
        services.selected = uc^
        services.loaded = loaded
        return loaded^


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
    var convert = uc.library[].get_function[Int]("u_strFromUTF8" + uc.suffix)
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
    var convert = uc.library[].get_function[Int]("u_strToUTF8" + uc.suffix)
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
