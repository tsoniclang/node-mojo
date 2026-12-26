from std.memory import ArcPointer
from std.sys.info import CompilationTarget
from tsonic_runtime.loop import Loop
from tsonic_runtime.task import Pending
from ..stream.descriptor import Descriptor
from ..stream.native import NativeStream
from ..system.errors import terminated
from .launch import Plan, Process
from .pump import pump, receive, stop


@fieldwise_init
struct NativePlan(ImplicitlyCopyable, Identifiable):
    var plan: ArcPointer[Plan]

    def __is__(self, other: Self) -> Bool:
        return self.plan is other.plan


@fieldwise_init
struct NativeChild(ImplicitlyCopyable, Identifiable):
    var child: ArcPointer[Process]

    def __is__(self, other: Self) -> Bool:
        return self.child is other.child


def prepare(file: String, args: Span[String, _], cwd: Optional[Pointer[String, ImmUnsafeAnyOrigin]]) raises -> NativePlan:
    return NativePlan(ArcPointer(Plan(file, args, cwd)))


def configure(plan: NativePlan, input: String, output: String, errors: String, detached: Bool):
    plan.plan[].modes = [input, output, errors]
    plan.plan[].detached = detached


def useEnvironment(plan: NativePlan, entries: Span[String, _]) raises:
    var env = List[List[UInt8]](capacity=len(entries))
    for item in entries:
        env.append(terminated(item))
    plan.plan[].environment = env^


def startChild(plan: NativePlan, path: String, limit: UInt32, signal: Int32) raises -> NativeChild:
    return NativeChild(ArcPointer(Process(plan.plan[], path, Int(limit), signal)))


def childPipe(handle: NativeChild, index: Int32) -> Optional[NativeStream]:
    var fd = handle.child[].pipes.take(Int(index))
    if fd < 0:
        return None
    return NativeStream.opened(Descriptor(fd, True, False, False))


def endUnread(stream: NativeStream):
    stream.state[].eof = True
    stream.state[].descriptor = None


def processId(handle: NativeChild) -> Optional[Int32]:
    if handle.child[].pid < 0:
        return None
    return handle.child[].pid


def status(handle: NativeChild) -> Optional[Int32]:
    return handle.child[].status


def problem(handle: NativeChild) -> Optional[String]:
    if not handle.child[].error:
        return None
    return handle.child[].error.copy()


def killed(handle: NativeChild) -> Bool:
    return handle.child[].killed


def sendSignal(handle: NativeChild, number: Int32) raises -> Bool:
    return handle.child[].send(number)


def expired(mut loop: Loop, handle: NativeChild) raises:
    ref child = handle.child[]
    for fd in child.pipes.ends:
        if fd >= 0:
            loop.interrupt(fd)
    stop(child)


def childReady(mut loop: Loop, handle: NativeChild) raises -> Pending[NoneType]:
    comptime if CompilationTarget.is_macos():
        if handle.child[].status:
            return Pending[NoneType](NoneType())
    return loop.readable(handle.child[].fd)


def waitStatus(handle: NativeChild) raises:
    handle.child[].wait()


def closeInput(handle: NativeChild):
    handle.child[].pipes.close(0)


def outputReady(mut loop: Loop, handle: NativeChild, index: Int32) raises -> Pending[NoneType]:
    return loop.readable(handle.child[].pipes.ends[Int(index)])


def readOutput(mut loop: Loop, handle: NativeChild, index: Int32) raises -> Bool:
    if handle.child[].pipes.ends[Int(index)] < 0:
        return True
    var done = receive(handle.child[], Int(index))
    if handle.child[].error:
        expired(loop, handle)
    return done


def collect(handle: NativeChild, index: Int32) -> List[UInt8]:
    var result = List[UInt8]()
    swap(result, handle.child[].outputs[Int(index) - 1])
    return result^


def collectSync(handle: NativeChild, input: Span[UInt8, _], timeout: UInt32) raises:
    try:
        pump(handle.child[], input, timeout)
    except error:
        _ = handle.child[].send(9)
        handle.child[].wait()
        raise error^
