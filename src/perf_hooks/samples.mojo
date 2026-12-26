from std.math import ceil, sqrt
from std.memory import ArcPointer, bitcast
from tsonic_runtime.fault import Failure
from tsonic_runtime.loop import Handler, Loop, Timer, now
from tsonic_runtime.poller import idletime, measureidle


struct Clock(Defaultable, Movable):
    var start: Optional[UInt64]

    def __init__(out self):
        self.start = None


@fieldwise_init
struct NativeUsage(Movable):
    var busy: UInt64
    var blocked: UInt64

    def active(self) -> Float64:
        return Float64(self.busy) / 1_000_000.0

    def idle(self) -> Float64:
        return Float64(self.blocked) / 1_000_000.0


def sampleUsage(mut loop: Loop, mut clock: Clock) -> NativeUsage:
    if not clock.start:
        measureidle(loop)
        clock.start = now()
        return NativeUsage(0, 0)
    var elapsed = now() - clock.start.value()
    var idle = idletime(loop)
    return NativeUsage(elapsed - idle, idle)


def bucket(nanos: UInt64) -> Int:
    # Keep eleven significant bits, including the leading one.
    var units = nanos
    var offset = 0
    while units >= 2048:
        units >>= 1
        offset += 1024
    return offset + Int(units)


def upper(index: Int) -> UInt64:
    var shift = max(0, index // 1024 - 1)
    var base = UInt64(index - shift * 1024)
    return (base << UInt64(shift)) | ((UInt64(1) << UInt64(shift)) - 1)


struct Samples(Movable):
    var counts: List[UInt64]
    var count: UInt64
    var smallest: UInt64
    var largest: UInt64
    var average: Float64
    var squares: Float64

    def __init__(out self):
        self.counts = List[UInt64]()
        self.count = 0
        self.smallest = 0x7fff_ffff_ffff_ffff
        self.largest = 0
        self.average = 0.0
        self.squares = 0.0

    def record(mut self, nanos: UInt64):
        self.smallest = min(self.smallest, nanos)
        self.largest = max(self.largest, nanos)
        self.count += 1
        var difference = Float64(nanos) - self.average
        self.average += difference / Float64(self.count)
        self.squares += difference * (Float64(nanos) - self.average)
        var at = bucket(nanos)
        while len(self.counts) <= at:
            self.counts.append(0)
        self.counts[at] += 1

    def rank(self, percentile: Float64) -> UInt64:
        if not self.count:
            return 0
        var target = UInt64(ceil(Float64(self.count) * percentile / 100.0))
        var total: UInt64 = 0
        for i in range(len(self.counts)):
            total += self.counts[i]
            if total >= target and total:
                return min(self.largest, upper(i))
        return self.largest


@fieldwise_init
struct Monitoring(Movable):
    var token: Optional[Timer]
    var interval: UInt64
    var samples: Samples


@fieldwise_init
struct Wake(Handler, not Deinitable):
    var state: ArcPointer[Monitoring]
    var last: Optional[UInt64]

    def call(mut self, mut loop: Loop) raises Failure -> Optional[UInt64]:
        var current = now()
        if self.last:
            self.state[].samples.record(current - self.last.value())
        self.last = current
        return self.state[].interval

    def end(deinit self, mut loop: Loop) raises Failure:
        # disable already detached the token. A new timer can be active.
        pass


struct NativeDelay(Identifiable, ImplicitlyCopyable):
    var state: ArcPointer[Monitoring]

    def __init__(out self, resolution: UInt32):
        self.state = ArcPointer(Monitoring(None, UInt64(resolution) * 1_000_000, Samples()))

    def __is__(self, other: Self) -> Bool:
        return self.state is other.state

    def enable(self, mut loop: Loop) -> Bool:
        if self.state[].token:
            return False
        var token = loop.call(self.state[].interval, Wake(self.state, None))
        self.state[].token = token
        return True

    def disable(self, mut loop: Loop) -> Bool:
        if not self.state[].token:
            return False
        loop.cancel(self.state[].token.take())
        return True

    def reset(self):
        self.state[].samples = Samples()

    def min(self) -> Float64:
        return Float64(self.state[].samples.smallest)

    def max(self) -> Float64:
        return Float64(self.state[].samples.largest)

    def mean(self) -> Float64:
        if not self.state[].samples.count:
            return bitcast[DType.float64](UInt64(0x7ff8000000000000))
        return self.state[].samples.average

    def stddev(self) -> Float64:
        ref samples = self.state[].samples
        if not samples.count:
            return bitcast[DType.float64](UInt64(0x7ff8000000000000))
        return sqrt(samples.squares / Float64(samples.count))

    def percentile(self, percentile: Float64) -> Float64:
        return Float64(self.state[].samples.rank(percentile))
