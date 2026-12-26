# The clock and the timeline of performance. The design is docs/web/performance.md.

from std.memory import ArcPointer
from tsonic_runtime.loop import Loop, Timer
from ..timers.handles import Delivery, Tick

from ..system.clock import monotonic_ns, process_age, realtime_ns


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
        var age: Float64
        try:
            age = process_age() * 1000.0
        except:
            # Without a process record the origin is the first use.
            age = 0.0
        self.origin = Float64(monotonic_ns()) / 1_000_000.0 - age
        self.realtime = Float64(realtime_ns()) / 1_000_000.0 - age
        self.history = NativeEntries(ArcPointer(List[_Entry]()))
        self.active = []


def nativeNow(mut timeline: Timeline) -> Float64:
    return Float64(monotonic_ns()) / 1_000_000.0 - timeline.origin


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
