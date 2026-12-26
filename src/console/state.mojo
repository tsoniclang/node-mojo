from std.memory import ArcPointer
from std.collections import Dict


struct _Counters(Movable):
    var counts: Dict[String, Int64]
    var times: Dict[String, Int64]
    var depth: UInt32

    def __init__(out self):
        self.counts = Dict[String, Int64]()
        self.times = Dict[String, Int64]()
        self.depth = 0


struct ConsoleState(ImplicitlyCopyable, Identifiable):
    var data: ArcPointer[_Counters]

    def __init__(out self):
        var data = _Counters()
        self.data = ArcPointer(data^)

    def __is__(self, other: Self) -> Bool:
        return self.data is other.data

    def depth(self) -> UInt32:
        return self.data[].depth

    def setDepth(self, value: UInt32):
        self.data[].depth = value

    def count(self, label: String) -> Optional[Int64]:
        return self.data[].counts.get(label)

    def setCount(self, label: String, value: Int64):
        self.data[].counts[label] = value

    def start(self, label: String) -> Optional[Int64]:
        return self.data[].times.get(label)

    def setStart(self, label: String, value: Optional[Int64]):
        if value:
            self.data[].times[label] = value.value()
        else:
            _ = self.data[].times.pop(label, Int64(0))


struct Store(Defaultable, Movable):
    var state: Optional[ConsoleState]

    def __init__(out self):
        self.state = None


def defaultState(mut state: Store) -> ConsoleState:
    if not state.state:
        state.state = ConsoleState()
    return state.state.value()
