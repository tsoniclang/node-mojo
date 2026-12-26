# The clock and the timeline of performance. The design is docs/web/performance.md.

from std.ffi import external_call
from std.memory import ArcPointer
from tsonic_runtime.loop import Loop, Timer
from ..timers.handles import Delivery, Tick

# The numbers of the clocks of Linux.
comptime _REALTIME: Int32 = 0
comptime _MONOTONIC: Int32 = 1
comptime _BOOTTIME: Int32 = 7
# `sysconf(_SC_CLK_TCK)`.
comptime _TICKS: Int32 = 2


@fieldwise_init
struct _Timespec(TrivialRegisterPassable):
    var seconds: Int64
    var nanoseconds: Int64


def _milliseconds(clock: Int32) -> Float64:
    var time = _Timespec(0, 0)
    # These clocks exist on every Linux and the pointer is valid, so the call cannot fail.
    _ = external_call["clock_gettime", Int32](clock, Pointer(to=time))
    return Float64(time.seconds) * 1000.0 + Float64(time.nanoseconds) / 1_000_000.0


def _age() raises -> Float64:
    """The milliseconds since the process started, from the start time in /proc, which counts ticks since the boot."""
    with open("/proc/self/stat", "r") as file:
        var text = file.read()
        # The name of the program is in parentheses and can contain anything, so the fields are counted after it.
        var fields = String(text[byte = text.rfind(")").value() + 2 :]).split(" ")
        var ticks = Float64(Int(String(fields[19])))
        var each = external_call["sysconf", Int](_TICKS)
        return _milliseconds(_BOOTTIME) - ticks * 1000.0 / Float64(each)


struct _Entry(Copyable, Movable):
    var name: String
    var kind: String
    var start: Float64
    var duration: Float64
    var detail: Optional[String]

    def __init__(out self, name: String, kind: String, start: Float64, duration: Float64, detail: Optional[String]):
        self.name = name
        self.kind = kind
        self.start = start
        self.duration = duration
        self.detail = detail.copy()


@fieldwise_init
struct NativeEntries(Identifiable, ImplicitlyCopyable):
    var entries: ArcPointer[List[_Entry]]

    def __is__(self, other: Self) -> Bool:
        return self.entries is other.entries


struct _Observation(Movable):
    var token: Optional[Timer]
    var single: Optional[Bool]
    var marks: Bool
    var measures: Bool
    var records: List[_Entry]

    def __init__(out self):
        self.token = None
        self.single = None
        self.marks = False
        self.measures = False
        self.records = []

    def append(mut self, mut loop: Loop, entry: _Entry):
        if len(self.records) == 0 and self.token:
            loop.refresh(self.token.value(), 0)
        self.records.append(entry.copy())


@fieldwise_init
struct NativeObserver(Identifiable, ImplicitlyCopyable):
    var state: ArcPointer[_Observation]

    def __is__(self, other: Self) -> Bool:
        return self.state is other.state


struct Timeline(Defaultable, Movable):
    """The state of one thread: where its times begin and what was recorded."""

    var origin: Float64
    var realtime: Float64
    var history: NativeEntries
    var active: List[NativeObserver]

    def __init__(out self):
        var age = 0.0
        try:
            age = _age()
        except:
            # Without /proc the origin is the first use.
            age = 0.0
        self.origin = _milliseconds(_MONOTONIC) - age
        self.realtime = _milliseconds(_REALTIME) - age
        self.history = NativeEntries(ArcPointer(List[_Entry]()))
        self.active = []


def nativeNow(mut timeline: Timeline) -> Float64:
    return _milliseconds(_MONOTONIC) - timeline.origin


def nativeTimeOrigin(mut timeline: Timeline) -> Float64:
    return timeline.realtime


def nativeRecord(
    mut loop: Loop, mut timeline: Timeline, name: String, entryType: String,
    startTime: Float64, duration: Float64, var detail: Optional[String]
):
    var entry = _Entry(name, entryType, startTime, duration, detail)
    for observer in timeline.active:
        ref state = observer.state[]
        if state.marks if entryType == "mark" else state.measures:
            state.append(loop, entry)
    timeline.history.entries[].append(entry^)


def nativeTimeline(mut timeline: Timeline) -> NativeEntries:
    return timeline.history


def nativeCount(source: NativeEntries) -> UInt32:
    return UInt32(len(source.entries[]))


def nativeName(source: NativeEntries, index: UInt32) raises -> String:
    return source.entries[][_checked(source, index)].name


def nativeDetail(source: NativeEntries, index: UInt32) raises -> Optional[String]:
    return source.entries[][_checked(source, index)].detail.copy()


def nativeType(source: NativeEntries, index: UInt32) raises -> String:
    return source.entries[][_checked(source, index)].kind


def nativeStart(source: NativeEntries, index: UInt32) raises -> Float64:
    return source.entries[][_checked(source, index)].start


def nativeDuration(source: NativeEntries, index: UInt32) raises -> Float64:
    return source.entries[][_checked(source, index)].duration


def _checked(source: NativeEntries, index: UInt32) raises -> Int:
    if Int(index) >= len(source.entries[]):
        raise Error("ERR_OUT_OF_RANGE: no entry " + String(index))
    return Int(index)


def nativeClear(mut timeline: Timeline, entryType: String, var name: Optional[String]):
    var kept = List[_Entry]()
    for entry in timeline.history.entries[]:
        if entry.kind != entryType or (name and entry.name != name.value()):
            kept.append(entry.copy())
    timeline.history.entries[] = kept^


def nativeObserver() -> NativeObserver:
    return NativeObserver(ArcPointer(_Observation()))


def nativeRegister[F: Tick, //](mut loop: Loop, observer: NativeObserver, var handler: F):
    observer.state[].token = loop.register(Delivery[F](handler^))


def nativeObserve(
    mut loop: Loop, mut timeline: Timeline, observer: NativeObserver,
    types: Span[String, _], single: Bool, buffered: Bool
) raises:
    ref state = observer.state[]
    if Bool(state.single) and state.single.value() != single:
        raise Error("ERR_INVALID_ARG_VALUE: Cannot switch observation mode")
    if not state.single:
        timeline.active.append(observer)
    state.single = single
    if not single:
        state.marks = False
        state.measures = False
    for kind in types:
        if kind == "mark":
            state.marks = True
        elif kind == "measure":
            state.measures = True
        else:
            continue
        if single and buffered:
            for entry in timeline.history.entries[]:
                if entry.kind == kind:
                    state.append(loop, entry)


def nativeDisconnect(mut timeline: Timeline, observer: NativeObserver):
    ref state = observer.state[]
    if state.single:
        for i in range(len(timeline.active)):
            if timeline.active[i] is observer:
                _ = timeline.active.pop(i)
                break
    state.single = None
    state.marks = False
    state.measures = False
    state.records = []


def nativeEnd(mut loop: Loop, mut timeline: Timeline, observer: NativeObserver):
    nativeDisconnect(timeline, observer)
    if observer.state[].token:
        loop.cancel(observer.state[].token.take())


def nativeTake(observer: NativeObserver) -> NativeEntries:
    var entries = List[_Entry]()
    swap(entries, observer.state[].records)
    return NativeEntries(ArcPointer(entries^))
