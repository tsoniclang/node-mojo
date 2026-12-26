from tsonic_runtime.loop import Loop
from tsonic_runtime.task import Pending, Work
from .codec import Engine, Settings, whole
from .crc32 import checksum


struct Options(Movable):
    var value: Settings

    def __init__(out self, method: String, chunk: Optional[UInt32], maximum: Optional[Int64]):
        self.value = Settings(method, chunk, maximum)

    def tune(mut self, level: Optional[Int32], strategy: Optional[Int32], window: Optional[Int32], memory: Optional[Int32]):
        self.value.tune(level, strategy, window, memory)

    def framing(mut self, quality: Optional[Int32], mode: Optional[Int32], finish: Optional[Int32], flush: Optional[Int32]):
        self.value.framing(quality, mode, finish, flush)


def crc32Native(data: Span[UInt8, _], value: UInt32) -> UInt32:
    return checksum(data, value)


def sync(options: Options, data: Span[UInt8, _], supplied: Bool, dictionary: Span[UInt8, _]) raises -> List[UInt8]:
    return whole(options.value, data, supplied, dictionary)


@fieldwise_init
struct _Whole(Work):
    comptime Result = List[UInt8]
    var options: Options
    var data: List[UInt8]
    var supplied: Bool
    var dictionary: List[UInt8]

    def run(deinit self) raises -> List[UInt8]:
        return whole(self.options.value, Span(self.data), self.supplied, Span(self.dictionary))


def task(
    mut loop: Loop, var options: Options, var data: List[UInt8], supplied: Bool, var dictionary: List[UInt8]
) -> Pending[List[UInt8]]:
    return loop.work(_Whole(options^, data^, supplied, dictionary^))


struct NativeCodec(Movable):
    var engine: Engine
    var data: List[UInt8]
    var dictionary: List[UInt8]
    var output: Optional[List[UInt8]]

    def __init__(out self, options: Options, supplied: Bool, var dictionary: List[UInt8]) raises:
        self.data = []
        self.engine = Engine(options.value, supplied, Span(dictionary))
        self.dictionary = dictionary^
        self.output = None

    def take(mut self) -> Optional[List[UInt8]]:
        var value = self.output^
        self.output = None
        return value^


@fieldwise_init
struct _Step(Work):
    comptime Result = NativeCodec
    var state: NativeCodec
    var data: Optional[List[UInt8]]
    var final: Bool

    def run(deinit self) raises -> NativeCodec:
        var state = self.state^
        var input = self.data^
        if input:
            state.data = input.take()
            state.engine.begin(Span(state.data), self.final)
        state.output = state.engine.next(Span(state.data), Span(state.dictionary))
        if not state.output:
            state.data = []
        return state^


def step(
    mut loop: Loop, var state: NativeCodec, var data: Optional[List[UInt8]], final: Bool
) -> Pending[NativeCodec]:
    return loop.work(_Step(state^, data^, final))
