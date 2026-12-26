from tsonic_runtime.loop import Loop
from tsonic_runtime.task import Pending, Signal


@fieldwise_init
struct NativeSignal(ImplicitlyCopyable, Identifiable):
    var signal: Signal

    def __is__(self, other: Self) -> Bool:
        return self.signal.token.slot == other.signal.token.slot and self.signal.token.turn == other.signal.token.turn


def nativeSignal(mut loop: Loop) -> NativeSignal:
    return NativeSignal(Signal(loop))


def nativeWait(signal: NativeSignal) -> Pending[NoneType]:
    return signal.signal.pending()


def nativeWake(mut loop: Loop, signal: NativeSignal):
    signal.signal.wake(loop)
