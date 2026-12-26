from tsonic_runtime.loop import Loop
from .handles import Tick, schedule
from .tokens import ImmediateHandle, TimeoutHandle


def setTimeoutNative[F: Tick, //](mut loop: Loop, var callback: F, delay: UInt32, repeat: Bool) -> TimeoutHandle:
    return TimeoutHandle(schedule(loop, callback^, delay, repeat))


def setImmediateNative[F: Tick, //](mut loop: Loop, var callback: F) -> ImmediateHandle:
    return ImmediateHandle(schedule(loop, callback^, 0, False))


def clearTimeoutNative(mut loop: Loop, timer: TimeoutHandle):
    timer.timer.cancel(loop)


def clearImmediateNative(mut loop: Loop, immediate: ImmediateHandle):
    immediate.timer.cancel(loop)


def refreshNativeTimer(mut loop: Loop, timer: TimeoutHandle):
    timer.timer.refresh(loop)


def refTimeoutNative(timer: TimeoutHandle):
    timer.timer.set_ref(True)


def unrefTimeoutNative(timer: TimeoutHandle):
    timer.timer.set_ref(False)


def hasRefTimeoutNative(timer: TimeoutHandle) -> Bool:
    return timer.timer.has_ref()


def isClosedTimeoutNative(timer: TimeoutHandle) -> Bool:
    return timer.timer.is_closed()


def refImmediateNative(immediate: ImmediateHandle):
    immediate.timer.set_ref(True)


def unrefImmediateNative(immediate: ImmediateHandle):
    immediate.timer.set_ref(False)


def hasRefImmediateNative(immediate: ImmediateHandle) -> Bool:
    return immediate.timer.has_ref()


def isClosedImmediateNative(immediate: ImmediateHandle) -> Bool:
    return immediate.timer.is_closed()
