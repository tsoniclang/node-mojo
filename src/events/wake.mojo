from tsonic_runtime.loop import Loop
from tsonic_runtime.task import Pending, Signal

@fieldwise_init
struct WakeHandle(ImplicitlyCopyable, Movable, Identifiable):
    var signal: Signal

    def __is__(self, other: Self) -> Bool:
        var a = self.signal.token
        var b = other.signal.token
        return a.slot == b.slot and a.turn == b.turn


def createWakeHandle(mut loop: Loop) -> WakeHandle:
    return WakeHandle(Signal(loop))


def waitFor(handle: WakeHandle) -> Pending[NoneType]:
    return handle.signal.pending()


def wakeWait(mut loop: Loop, handle: WakeHandle):
    handle.signal.wake(loop)
