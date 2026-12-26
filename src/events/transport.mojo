from tsonic_runtime.loop import Loop, Timer
from tsonic_runtime.fault import Failure
from tsonic_runtime.events import unhandled
from ..timers.handles import Delivery, Tick


@fieldwise_init
struct NativeTurn(ImplicitlyCopyable, Identifiable):
    var timer: Timer

    def __is__(self, other: Self) -> Bool:
        var a = self.timer.token
        var b = other.timer.token
        return a.slot == b.slot and a.turn == b.turn


def nativeTurn[F: Tick, //](mut loop: Loop, var handler: F) -> NativeTurn:
    return NativeTurn(loop.register(Delivery[F](handler^)))


def uncaught(mut loop: Loop, message: String) raises Failure:
    unhandled(loop, Failure(message, "node:events"), task=False)


def nativeRefresh(mut loop: Loop, turn: NativeTurn):
    loop.refresh(turn.timer, 0)


def nativeCancel(mut loop: Loop, turn: NativeTurn):
    loop.cancel(turn.timer)
