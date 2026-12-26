# Each handle owns the unfinished character sequence of one ICU converter.
from std.memory import ArcPointer
from std.os import abort
from ..intl.icu import ICU, terminated, utf8


struct _Converter(Movable):
    var icu: ICU
    var address: Int
    var fatal: Bool

    def __init__(out self, var uc: ICU, label: String, fatal: Bool) raises:
        _ = uc.library[].get_function[NoneType]("ucnv_close" + uc.suffix)
        var open = uc.library[].get_function[Int]("ucnv_open" + uc.suffix)
        var status = Int32(0)
        var name = terminated(label)
        var address = open(name.as_bytes().unsafe_ptr(), Pointer(to=status))
        if status > 0 or not address:
            raise Error("ERR_ENCODING_NOT_SUPPORTED: " + label)
        self.icu = uc^
        self.address = address
        self.fatal = fatal

    def __deinit__(deinit self):
        try:
            self._close()
        except:
            abort()

    def _close(self) raises:
        ref uc = self.icu
        var close = uc.library[].get_function[NoneType]("ucnv_close" + uc.suffix)
        close(self.address)

    def stop_on_error(self) raises:
        ref uc = self.icu
        var set = uc.library[].get_function[NoneType]("ucnv_setToUCallBack" + uc.suffix)
        var stop = uc.library[].get_symbol[NoneType]("UCNV_TO_U_CALLBACK_STOP" + uc.suffix)
        if not stop:
            raise Error("ERR_ICU: Missing converter stop action")
        var status = Int32(0)
        set(self.address, Int(stop.value()), Int(0), Int(0), Int(0), Pointer(to=status))
        if status > 0:
            raise Error("ERR_ICU: Setting the converter stop action failed")

    def read(self, data: Span[UInt8, _], stream: Bool) raises -> String:
        ref uc = self.icu
        var decode = uc.library[].get_function[NoneType]("ucnv_toUnicode" + uc.suffix)
        var reset = uc.library[].get_function[NoneType]("ucnv_resetToUnicode" + uc.suffix)
        var source = data.unsafe_ptr()
        var limit = source.unsafe_offset(len(data))
        # A completed multibyte character may begin in the previous input.
        var units = List[UInt16](unsafe_uninit_length=len(data) + 4)
        var dest = units.unsafe_ptr()
        var end = dest.unsafe_offset(len(units))
        while True:
            var status = Int32(0)
            decode(self.address, Pointer(to=dest), Int(end), Pointer(to=source), Int(limit),
                   Int(0), UInt8(not stream), Pointer(to=status))
            if status <= 0:
                break
            # The stop callback leaves the source after the invalid sequence.
            if status < 10 or status > 12:
                reset(self.address)
                raise Error(String("ERR_ICU: ucnv_toUnicode ", status))
            if self.fatal:
                reset(self.address)
                raise Error("ERR_ENCODING_INVALID_ENCODED_DATA: The encoded data was not valid")
            if dest == end:
                reset(self.address)
                raise Error("ERR_ICU: No space for a replacement character")
            dest[] = 0xFFFD
            dest = dest.unsafe_offset(1)
        var count = dest - units.unsafe_ptr()
        return utf8(uc, Span(units)[:count])


@fieldwise_init
struct LegacyDecoder(ImplicitlyCopyable, Identifiable):
    var state: ArcPointer[_Converter]

    def __is__(self, other: Self) -> Bool:
        return self.state is other.state


def converter(uc: ICU, label: String, fatal: Bool) raises -> LegacyDecoder:
    var item = _Converter(uc, label, fatal)
    item.stop_on_error()
    return LegacyDecoder(ArcPointer(item^))


def convert(decoder: LegacyDecoder, data: Span[UInt8, _], stream: Bool) raises -> String:
    return decoder.state[].read(data, stream)
