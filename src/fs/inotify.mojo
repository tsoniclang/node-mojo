from std.memory import ArcPointer
from std.sys.info import CompilationTarget
from tsonic_runtime.loop import Loop
from tsonic_runtime.task import Pending
from . import watch_linux, watch_darwin

trait Watching(Movable, Deinitable):
    @staticmethod
    def start(path: String, basename: String, recursive: Bool) raises -> Self:
        ...

    def descriptor(self) -> Int32:
        ...

    def takeName(mut self) -> String:
        ...

    def poll(mut self) raises -> Optional[String]:
        ...

    def close(mut self):
        ...


comptime _State: Watching = watch_linux.State if CompilationTarget.is_linux() else watch_darwin.State


@fieldwise_init
struct NativeWatch(ImplicitlyCopyable, Identifiable):
    var state: ArcPointer[_State]

    def __is__(self, other: Self) -> Bool:
        return self.state is other.state


def watchOpen(path: String, basename: String, recursive: Bool) raises -> NativeWatch:
    return NativeWatch(ArcPointer(_State.start(path, basename, recursive)))


def watchNext(source: NativeWatch) raises -> Optional[String]:
    return source.state[].poll()


def watchName(source: NativeWatch) -> String:
    return source.state[].takeName()


def watchReady(mut loop: Loop, source: NativeWatch) raises -> Pending[NoneType]:
    return loop.readable(source.state[].descriptor())


def watchClosed(source: NativeWatch) -> Bool:
    return source.state[].descriptor() < 0


def watchClose(mut loop: Loop, source: NativeWatch):
    var fd = source.state[].descriptor()
    if fd >= 0:
        loop.interrupt(fd)
        source.state[].close()
