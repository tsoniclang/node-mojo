from std.memory import ArcPointer
from tsonic_runtime.callback import Callback
from tsonic_runtime.fault import Failure
from tsonic_runtime.loop import Handler, Loop, Timer


trait Tick(Callback):
    def invoke(self, mut loop: Loop) raises Failure:
        ...


@fieldwise_init
struct Delivery[F: Tick](Handler, not Deinitable):
    var callback: Self.F

    def call(mut self, mut loop: Loop) raises Failure -> Optional[UInt64]:
        self.callback.invoke(loop)
        return None

    def end(deinit self, mut loop: Loop) raises Failure:
        self.callback^.end(loop)


@fieldwise_init
struct Registration(Movable):
    var token: Optional[Timer]
    var delay: UInt64
    var referenced: Bool
    var cancelled: Bool


struct NativeTimer(ImplicitlyCopyable, Identifiable):
    var state: ArcPointer[Registration]

    def __init__(out self, delay: UInt64):
        self.state = ArcPointer(Registration(None, delay, True, False))

    def __is__(self, other: Self) -> Bool:
        return self.state is other.state

    def cancel(self, mut loop: Loop):
        self.state[].cancelled = True
        if self.state[].token:
            var timer = self.state[].token.take()
            loop.cancel(timer)

    def refresh(self, mut loop: Loop):
        if self.state[].token:
            loop.refresh(self.state[].token.value(), self.state[].delay)

    def is_closed(self) -> Bool:
        return not self.state[].token

    def has_ref(self) -> Bool:
        return not self.is_closed() and self.state[].referenced

    def set_ref(self, value: Bool):
        if self.state[].token:
            self.state[].referenced = value

    def cancelled(self) -> Bool:
        return self.state[].cancelled


@fieldwise_init
struct Scheduled[F: Tick](Handler, not Deinitable):
    var handle: NativeTimer
    var callback: Self.F
    var repeat: Bool

    def call(mut self, mut loop: Loop) raises Failure -> Optional[UInt64]:
        if not self.repeat:
            self.handle.state[].token = None
        self.callback.invoke(loop)
        if self.repeat:
            return self.handle.state[].delay
        return None

    def end(deinit self, mut loop: Loop) raises Failure:
        self.handle.state[].token = None
        self.callback^.end(loop)


def schedule[F: Tick, //](mut loop: Loop, var callback: F, delay: UInt32, repeat: Bool) -> NativeTimer:
    var nanos = UInt64(delay) * 1_000_000
    var timer = NativeTimer(nanos)
    var token = loop.call(nanos, Scheduled[F](timer, callback^, repeat))
    timer.state[].token = token
    return timer^
