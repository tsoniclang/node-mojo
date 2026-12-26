from std.ffi import external_call


@fieldwise_init
struct Timespec(TrivialRegisterPassable):
    var seconds: Int64
    var nanoseconds: Int64


@fieldwise_init
struct CalendarTime(Copyable, Movable):
    """LP64 `struct tm` on both hosts."""

    var seconds: Int32
    var minutes: Int32
    var hours: Int32
    var day: Int32
    var month: Int32
    var year: Int32
    var weekday: Int32
    var yearday: Int32
    var daylight: Int32
    var offset: Int64
    var zone: Int


def empty() -> CalendarTime:
    return CalendarTime(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)


def milliseconds_now() -> Int64:
    var time = Timespec(0, 0)
    # CLOCK_REALTIME is 0. With this clock and a valid pointer the call cannot fail.
    _ = external_call["clock_gettime", Int32](Int32(0), Pointer(to=time))
    return time.seconds * 1000 + time.nanoseconds // 1_000_000


def append_padded(mut out: List[UInt8], value: Int64, width: Int):
    var digits = Array[UInt8, 24](fill=0)
    var count = 0
    var rest = value
    if rest == 0:
        digits[0] = UInt8(0x30)
        count = 1
    else:
        while rest > 0:
            digits[count] = UInt8(48 + rest % 10)
            rest //= 10
            count += 1
    while count < width:
        digits[count] = UInt8(0x30)
        count += 1
    var at = count - 1
    while at >= 0:
        out.append(digits[at])
        at -= 1


def append_year(mut out: List[UInt8], year: Int64):
    if year < 0:
        out.append(UInt8(0x2D))
        append_padded(out, -year, 4)
    else:
        append_padded(out, year, 4)


def append_weekday(mut out: List[UInt8], day: Int32):
    var at = Int(day) * 3
    out.extend("SunMonTueWedThuFriSat".as_bytes()[at : at + 3])


def append_month(mut out: List[UInt8], month: Int32):
    var at = Int(month) * 3
    out.extend("JanFebMarAprMayJunJulAugSepOctNovDec".as_bytes()[at : at + 3])


def append_time(mut out: List[UInt8], parts: CalendarTime):
    append_padded(out, Int64(parts.hours), 2)
    out.append(UInt8(0x3A))
    append_padded(out, Int64(parts.minutes), 2)
    out.append(UInt8(0x3A))
    append_padded(out, Int64(parts.seconds), 2)


def utc_text(milliseconds: Int64) -> String:
    var seconds = milliseconds // 1000
    var parts = empty()
    _ = external_call["gmtime_r", Int](Pointer(to=seconds), Pointer(to=parts))
    var out = List[UInt8](capacity=64)
    append_weekday(out, parts.weekday)
    out.extend(", ".as_bytes())
    append_padded(out, Int64(parts.day), 2)
    out.append(UInt8(0x20))
    append_month(out, parts.month)
    out.append(UInt8(0x20))
    append_year(out, Int64(parts.year) + 1900)
    out.append(UInt8(0x20))
    append_time(out, parts)
    out.extend(" GMT".as_bytes())
    return String(unsafe_from_utf8=out)
