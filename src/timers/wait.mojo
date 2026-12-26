from std.memory import ArcPointer
from tsonic_runtime.fault import Failure
from tsonic_runtime.loop import Loop
from tsonic_runtime.task import Pending, Signal
from .handles import NativeTimer, Tick, schedule


def timeoutWait(mut loop: Loop, delay: UInt32, referenced: Bool) -> Pending[NoneType]:
    return loop.sleep(UInt64(delay) * 1_000_000)


def immediateWait(mut loop: Loop, referenced: Bool) -> Pending[NoneType]:
    return loop.sleep(0)


@fieldwise_init
struct Ticks(Movable):
    var count: UInt64
    var waiter: Optional[Signal]


@fieldwise_init
struct Increase(Tick, not Deinitable):
    var ticks: ArcPointer[Ticks]

    def invoke(self, mut loop: Loop) raises Failure:
        if self.ticks[].waiter:
            var waiter = self.ticks[].waiter.take()
            waiter.wake(loop)
        else:
            self.ticks[].count += 1

    def end(deinit self, mut loop: Loop) raises Failure:
        pass


@fieldwise_init
struct IntervalHandle(ImplicitlyCopyable, Movable, Identifiable):
    var ticks: ArcPointer[Ticks]
    var timer: NativeTimer

    def __is__(self, other: Self) -> Bool:
        return self.ticks is other.ticks


def startInterval(mut loop: Loop, delay: UInt32, referenced: Bool) -> IntervalHandle:
    var ticks = ArcPointer(Ticks(0, None))
    var timer = schedule(loop, Increase(ticks), delay, True)
    timer.set_ref(referenced)
    return IntervalHandle(ticks^, timer^)


def intervalWait(mut loop: Loop, interval: IntervalHandle) -> Pending[NoneType]:
    if interval.ticks[].count > 0:
        interval.ticks[].count -= 1
        return Pending[NoneType](NoneType())
    var waiter = Signal(loop)
    interval.ticks[].waiter = waiter
    return waiter.pending()


def clearInterval(mut loop: Loop, interval: IntervalHandle):
    interval.timer.cancel(loop)
