from std.sys.info import CompilationTarget
from std.ffi import external_call
from std.collections import Deque
from std.memory import ArcPointer
from tsonic_runtime.task import Pending
from .signals import SignalSet
from ..system.errno import EINTR
from ..system.errors import errno, failure as system_failure
from tsonic_runtime.block import Address
from tsonic_runtime.callback import Callback, Called
from tsonic_runtime.events import Ending, Uncaught, onending, onuncaught, unhandled, exitnow
from tsonic_runtime.fault import Failure
from tsonic_runtime.loop import Handler, Loop, Timer
from ..system.write import write_all


trait Status(Callback):
    def invoke(self, mut loop: Loop, number: Int32) raises Failure:
        ...


trait Notice(Callback):
    def invoke(
        self, mut loop: Loop, message: String, name: String,
        code: Optional[Pointer[String, ImmUnsafeAnyOrigin]], detail: Optional[Pointer[String, ImmUnsafeAnyOrigin]]
    ) raises Failure:
        ...


@fieldwise_init
struct Message(Movable):
    var number: Int32
    var message: String
    var name: String
    var code: Optional[String]
    var detail: Optional[String]

    @staticmethod
    def status(number: Int32) -> Self:
        return Self(number, "", "", None, None)


def status[F: Status](at: Address, mut loop: Loop, event: Message) raises Failure:
    at.unsafe_bitcast[F]()[].invoke(loop, event.number)


def invoke[F: Notice](at: Address, mut loop: Loop, event: Message) raises Failure:
    var code: Optional[Pointer[String, ImmUnsafeAnyOrigin]] = None
    var detail: Optional[Pointer[String, ImmUnsafeAnyOrigin]] = None
    if event.code:
        code = Pointer(to=event.code.value()).unsafe_origin_cast[ImmUnsafeAnyOrigin]()
    if event.detail:
        detail = Pointer(to=event.detail.value()).unsafe_origin_cast[ImmUnsafeAnyOrigin]()
    at.unsafe_bitcast[F]()[].invoke(loop, event.message, event.name, code, detail)


comptime Call = def(Address, mut Loop, Message) raises Failure thin -> None
comptime Action = Called[Call]
comptime _BEFORE = -1
comptime _EXIT = -2
comptime _UNCAUGHT = -3
comptime _REJECTION = -4
comptime _WARNING = -5


@fieldwise_init
struct Slot(Movable):
    var channel: Int
    var callback: Optional[Action]
    var active: Int
    var closed: Bool


def _release(slot: ArcPointer[Slot], mut loop: Loop) raises Failure:
    if slot[].closed and slot[].active == 0 and slot[].callback:
        var action = slot[].callback.take()
        action.finish(action.at, loop)


def _notify(slot: ArcPointer[Slot], mut loop: Loop, event: Message) raises Failure:
    var call = slot[].callback.value().call
    var at = slot[].callback.value().at
    slot[].active += 1
    try:
        call(at, loop, event)
    finally:
        slot[].active -= 1
        _release(slot, loop)


struct Registry(Movable):
    var slots: List[ArcPointer[Slot]]
    var warnings: Deque[Message]
    var terminal: Terminal
    var turn: Optional[Timer]
    var signals: SignalSet
    var private_key: Int

    def __init__(out self):
        self.slots = {}
        self.warnings = Deque[Message]()
        self.terminal = Terminal()
        self.turn = None
        self.signals = SignalSet()
        self.private_key = -32


def deliver(
    state: ArcPointer[Registry], mut loop: Loop, channel: Int, event: Message
) raises Failure -> Bool:
    var snapshot = List[ArcPointer[Slot]]()
    for slot in state[].slots:
        if slot[].channel == channel:
            snapshot.append(slot)
    var last: Optional[Failure] = None
    for slot in snapshot:
        if not slot[].closed:
            try:
                _notify(slot, loop, event)
            except failure:
                if channel != _EXIT and channel != _BEFORE:
                    raise failure^
                last = failure^
    if last:
        raise last.take()
    return Bool(snapshot)


def flush(state: ArcPointer[Registry], mut loop: Loop) raises Failure:
    while len(state[].warnings):
        var message: Message
        try:
            message = state[].warnings.popleft()
        except:
            raise Failure("Missing warning", "node:process")
        var text = String("(node:", external_call["getpid", Int32](), ") ")
        if message.code:
            text += "[" + message.code.value() + "] "
        text += message.name + ": " + message.message
        if message.detail:
            text += "\n" + message.detail.value()
        text += "\n"
        if write_all(2, text.as_bytes()):
            raise Failure("write: cannot write warning", "node:process")
        try:
            _ = deliver(state, loop, _WARNING, message)
        except cause:
            unhandled(loop, cause^, task=False)


@fieldwise_init
struct Warnings(Handler, not Deinitable):
    var state: ArcPointer[Registry]

    def call(mut self, mut loop: Loop) raises Failure -> Optional[UInt64]:
        try:
            flush(self.state, loop)
        finally:
            self.state[].turn = None
        return None

    def end(deinit self, mut loop: Loop) raises Failure:
        pass


@fieldwise_init
struct ProgramEnd(Ending, not Deinitable):
    var state: ArcPointer[Registry]

    def call(self, mut loop: Loop, before: Bool, code: Int32) raises Failure:
        if before:
            flush(self.state, loop)
        try:
            _ = deliver(self.state, loop, _BEFORE if before else _EXIT, Message.status(code))
        finally:
            if not before:
                self.state[].terminal.restore()

    def end(deinit self, mut loop: Loop) raises Failure:
        var last: Optional[Failure] = None
        while self.state[].slots:
            var slot = self.state[].slots.pop()
            if slot[].channel > 0:
                var number = Int32(slot[].channel)
                if self.state[].signals.has(number):
                    var code = self.state[].signals.restore(number)
                    if code:
                        last = Failure(String(system_failure("sigaction", code)), "node:process")
            slot[].closed = True
            try:
                _release(slot, loop)
            except failure:
                last = failure^
        if last:
            raise last.take()


@fieldwise_init
struct ProgramError(Uncaught, not Deinitable):
    var state: ArcPointer[Registry]

    def call(self, mut loop: Loop, failure: Failure, task: Bool) raises Failure -> Bool:
        var event = Message(0, failure.text, "", None, None)
        if task and deliver(self.state, loop, _REJECTION, event):
            return True
        return deliver(self.state, loop, _UNCAUGHT, event)

    def end(deinit self, mut loop: Loop) raises Failure:
        pass


struct Source(Defaultable, Movable):
    var state: Optional[ArcPointer[Registry]]

    def __init__(out self):
        self.state = None

    def get(mut self, mut loop: Loop) -> ArcPointer[Registry]:
        if not self.state:
            var state = ArcPointer(Registry())
            onending(loop, ProgramEnd(state))
            onuncaught(loop, ProgramError(state))
            self.state = state
        return self.state.value()


@fieldwise_init
struct Ticket(ImplicitlyCopyable, Identifiable):
    var source: ArcPointer[Registry]
    var slot: ArcPointer[Slot]

    def __is__(self, other: Self) -> Bool:
        return self.slot is other.slot


def _listen[F: Callback](
    mut loop: Loop, mut source: Source, channel: Int, var handler: F, call: Call
) -> Ticket:
    var state = source.get(loop)
    var slot = ArcPointer(Slot(channel, Action(handler^, call), 0, False))
    state[].slots.append(slot)
    return Ticket(state, slot)


def endingListener[F: Status, //](mut loop: Loop, mut source: Source, before: Bool, var listener: F) -> Ticket:
    return _listen(loop, source, _BEFORE if before else _EXIT, listener^, status[F])


def failureListener[F: Notice, //](mut loop: Loop, mut source: Source, task: Bool, var listener: F) -> Ticket:
    return _listen(loop, source, _REJECTION if task else _UNCAUGHT, listener^, invoke[F])


def warningListener[F: Notice, //](mut loop: Loop, mut source: Source, var listener: F) -> Ticket:
    return _listen(loop, source, _WARNING, listener^, invoke[F])


def streamListener[F: Notice, //](mut loop: Loop, mut source: Source, fd: Int32, drain: Bool, var listener: F) -> Ticket:
    return _listen(loop, source, -6 - 2 * Int(fd) - Int(drain), listener^, invoke[F])


def detach(mut loop: Loop, ticket: Ticket) raises Failure:
    if ticket.slot[].closed:
        return
    ticket.slot[].closed = True
    for i in range(len(ticket.source[].slots)):
        if ticket.source[].slots[i] is ticket.slot:
            _ = ticket.source[].slots.pop(i)
            break
    var code = Int32(0)
    if ticket.slot[].channel > 0:
        var more = False
        for slot in ticket.source[].slots:
            if slot[].channel == ticket.slot[].channel:
                more = True
                break
        if not more:
            code = ticket.source[].signals.restore(Int32(ticket.slot[].channel))
            if ticket.source[].signals.empty():
                loop.interrupt(ticket.source[].signals.fd())
    _release(ticket.slot, loop)
    if code:
        raise Failure(String(system_failure("sigaction", code)), "node:process")


@fieldwise_init
struct Owner(ImplicitlyCopyable, Identifiable):
    var state: ArcPointer[Registry]

    def __is__(self, other: Self) -> Bool:
        return self.state is other.state


def eventOwner(mut loop: Loop, mut source: Source) -> Owner:
    return Owner(source.get(loop))


def prepareSignal(mut loop: Loop, mut source: Source, number: Int32) raises -> Bool:
    return source.get(loop)[].signals.install(number)


def signalListener[F: Status, //](mut loop: Loop, mut source: Source, number: Optional[Int32], var listener: F) -> Ticket:
    return _listen(loop, source, Int(number.value()) if number else 0, listener^, status[F])


def nextSignal(ticket: Ticket) raises -> Int32:
    return ticket.source[].signals.take()


def waitSignal(mut loop: Loop, ticket: Ticket) raises -> Pending[NoneType]:
    return loop.readable(ticket.source[].signals.fd())


def dispatchSignal(mut loop: Loop, ticket: Ticket, number: Int32) raises Failure:
    try:
        _ = deliver(ticket.source, loop, Int(number), Message.status(number))
    except cause:
        unhandled(loop, cause^, task=False)


def reportStream(mut loop: Loop, mut source: Source, fd: Int32, drain: Bool, message: String) raises Failure:
    if not source.state:
        return
    var state = source.state.value()
    var event = Message(fd, message, "", None, None)
    try:
        _ = deliver(state, loop, -6 - 2 * Int(fd) - Int(drain), event)
    except cause:
        unhandled(loop, cause^, task=False)


# Native termios. Retain the original block including control characters and speeds.
comptime _Flag = DType.uint32 if CompilationTarget.is_linux() else DType.uint64
comptime Termios = Array[Scalar[_Flag], 15 if CompilationTarget.is_linux() else 9]


struct Terminal(Defaultable, Movable):
    var saved: Optional[Termios]

    def __init__(out self):
        self.saved = None

    def restore(mut self):
        if self.saved:
            var previous = self.saved.take()
            while external_call["tcsetattr", Int32](Int32(0), Int32(0), Pointer(to=previous)) != 0:
                if errno() != EINTR:
                    self.saved = previous^
                    return

    def __deinit__(deinit self):
        self.restore()


def stdinIsRaw(mut source: Source) -> Bool:
    return Bool(source.state and source.state.value()[].terminal.saved)


def setStdinRawMode(mut loop: Loop, mut source: Source, enabled: Bool) raises:
    var state = source.get(loop)
    ref terminal = state[].terminal
    if enabled == Bool(terminal.saved):
        return
    var mode: Termios
    var previous = Termios(fill=0)
    if enabled:
        if external_call["tcgetattr", Int32](Int32(0), Pointer(to=previous)) != 0:
            var code = errno()
            raise system_failure("tcgetattr", code)
        mode = previous.copy()
        external_call["cfmakeraw", NoneType](Pointer(to=mode))
        # Node's input mode preserves terminal output processing.
        mode[1] = previous[1]
    else:
        mode = terminal.saved.value().copy()
    if external_call["tcsetattr", Int32](Int32(0), Int32(0), Pointer(to=mode)) != 0:
        var code = errno()
        raise system_failure("tcsetattr", code)
    if enabled:
        terminal.saved = previous^
    else:
        terminal.saved = None

def endProgram(mut loop: Loop, mut source: Source, code: Int32) -> Never:
    if source.state:
        source.state.value()[].terminal.restore()
    exitnow(loop, code)


def privateKey(mut loop: Loop, mut source: Source) -> Int64:
    var state = source.get(loop)
    state[].private_key -= 1
    return Int64(state[].private_key)


def privateListener[F: Status, //](mut loop: Loop, mut source: Source, key: Int64, var listener: F) -> Ticket:
    return _listen(loop, source, Int(key), listener^, status[F])


def dispatchPrivate(mut loop: Loop, mut source: Source, key: Int64, code: Int32) raises Failure:
    var state = source.get(loop)
    try:
        _ = deliver(state, loop, Int(key), Message.status(code))
    except error:
        unhandled(loop, error^, task=False)


def endPrivate(mut loop: Loop, mut source: Source, key: Int64) raises Failure:
    var state = source.get(loop)
    var snapshot = List[ArcPointer[Slot]]()
    for slot in state[].slots:
        if slot[].channel == Int(key):
            snapshot.append(slot)
    var problem: Optional[Failure] = None
    for slot in snapshot:
        try:
            detach(loop, Ticket(state, slot))
        except error:
            problem = error^
    if problem:
        raise problem.take()
