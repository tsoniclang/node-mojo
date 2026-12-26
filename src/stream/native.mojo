from std.ffi import external_call
from std.memory import ArcPointer
from tsonic_runtime.loop import Loop
from tsonic_runtime.task import Pending, Signal, Work
from ..system.descriptor import _flags, close_descriptor, open_path, read_at, write_at
from ..system.errors import EAGAIN, EINTR, errno, failure
from ..system.write import MSG_NOSIGNAL
from .descriptor import Descriptor, Read, Write, readable


@fieldwise_init
struct Request(Movable):
    var path: String
    var flags: String
    var mode: UInt32


struct Stream(Movable):
    var descriptor: Optional[ArcPointer[Descriptor]]
    var request: Optional[Request]
    var from_path: Bool
    var opening: Bool
    var automatic: Bool
    var position: Optional[Int64]
    var remaining: UInt64
    var count: UInt32
    var requested: Bool
    var eof: Bool
    var ended: Bool
    var data: Optional[List[UInt8]]
    var error: String

    def __init__(
        out self, var file: Optional[Descriptor], amount: UInt32
    ):
        self.descriptor = None
        self.request = None
        self.from_path = not file
        self.opening = self.from_path
        self.automatic = True
        if file:
            # Reading EOF on a duplex socket leaves the writer usable.
            self.automatic = not file.value().socket
            self.descriptor = ArcPointer(file.take())
        self.position = None
        self.remaining = UInt64(18446744073709551615)
        self.count = amount
        self.requested = False
        self.eof = False
        self.ended = False
        self.data = None
        self.error = ""


@fieldwise_init
struct NativeStream(ImplicitlyCopyable, Movable, Identifiable):
    var state: ArcPointer[Stream]

    @staticmethod
    def opened(var descriptor: Descriptor, amount: UInt32 = 65536) -> Self:
        return Self(ArcPointer(Stream(descriptor^, amount)))

    def __is__(self, other: Self) -> Bool:
        return self.state is other.state


@fieldwise_init
struct Open(Work):
    comptime Result = NativeStream
    var request: Request

    def run(deinit self) raises -> NativeStream:
        var fd = open_path(self.request.path, _flags(self.request.flags), Int32(self.request.mode))
        try:
            return NativeStream.opened(Descriptor.inspect(fd, True))
        except error:
            close_descriptor(fd)
            raise error^


@fieldwise_init
struct Port(Movable):
    var stream: NativeStream
    var owns: Bool
    var paused: Bool
    var closed: Bool
    var signal: Optional[Signal]


@fieldwise_init
struct Adoption(ImplicitlyCopyable, Movable, Identifiable):
    var port: ArcPointer[Port]

    def __is__(self, other: Self) -> Bool:
        return self.port is other.port

    def check(self) raises:
        if self.port[].stream.state[].error:
            raise Error(self.port[].stream.state[].error)
        var state = self.port[].stream.state
        if self.port[].closed or (not state[].descriptor and not state[].opening and not state[].eof and not state[].ended):
            raise Error("ERR_STREAM_PREMATURE_CLOSE: Premature close")

    def wake(self, mut loop: Loop):
        if self.port[].signal:
            self.port[].signal.take().wake(loop)


def fileRequest(var path: String, var flags: String, mode: UInt32, autoClose: Bool) -> NativeStream:
    var state = Stream(None, 65536)
    state.request = Request(path^, flags^, mode)
    state.automatic = autoClose
    return NativeStream(ArcPointer(state^))


def fileRange(file: NativeStream, start: Optional[Int64], end: Optional[Int64], count: UInt32):
    file.state[].position = start
    file.state[].count = count
    if end:
        file.state[].remaining = UInt64(end.value()) + 1
        if start:
            file.state[].remaining -= UInt64(start.value())


def opening(port: Adoption) -> Bool:
    return port.port[].stream.state[].opening


def openFile(mut loop: Loop, port: Adoption) -> Pending[NativeStream]:
    return loop.work(Open(port.port[].stream.state[].request.take()))


def opened(mut loop: Loop, port: Adoption, stream: NativeStream):
    var state = port.port[].stream.state
    if not port.port[].closed:
        state[].descriptor = stream.state[].descriptor.take()
    state[].opening = False
    port.wake(loop)


def _releaseAutomatic(mut loop: Loop, port: Adoption):
    var state = port.port[].stream.state
    if not port.port[].owns or not state[].automatic or not state[].descriptor:
        return
    if state[].descriptor.value()[].owns:
        loop.interrupt(state[].descriptor.value()[].fd)
        state[].descriptor = None


def failedFile(mut loop: Loop, port: Adoption, var error: String):
    var state = port.port[].stream.state
    state[].error = error^
    state[].opening = False
    _releaseAutomatic(loop, port)
    port.wake(loop)


def waitOpen(mut loop: Loop, port: Adoption) -> Pending[NoneType]:
    var signal = Signal(loop)
    port.port[].signal = signal
    return signal.pending()


def adopt(stream: NativeStream, owns: Bool) -> Adoption:
    return Adoption(ArcPointer(Port(stream, owns, False, False, None)))


def standardDescriptor(port: Adoption) -> Optional[Int32]:
    ref descriptor = port.port[].stream.state[].descriptor
    if port.port[].owns or not descriptor or descriptor.value()[].owns:
        return None
    var fd = descriptor.value()[].fd
    if fd >= 0 and fd <= 2:
        return fd
    return None


def regular(port: Adoption) -> Bool:
    var state = port.port[].stream.state
    return state[].opening or (Bool(state[].descriptor) and state[].descriptor.value()[].regular)


def _advance(mut state: Stream, count: Int):
    if state.position:
        state.position = state.position.value() + Int64(count)
    state.remaining -= UInt64(count)


def _limit(state: Stream) -> UInt32:
    return UInt32(min(state.remaining, UInt64(state.count)))


def _finishRead(mut loop: Loop, port: Adoption, var error: Optional[String]):
    var state = port.port[].stream.state
    if error:
        state[].error = error.take()
    else:
        state[].eof = True
    _releaseAutomatic(loop, port)


def takeBytes(mut loop: Loop, port: Adoption) raises -> Optional[List[UInt8]]:
    port.check()
    var state = port.port[].stream.state
    if state[].opening or port.port[].paused or state[].eof:
        return None
    if state[].data:
        return state[].data.take()
    if state[].remaining == 0:
        _finishRead(loop, port, None)
        return None
    var descriptor = state[].descriptor.value()
    if descriptor[].regular:
        return None
    var fd = descriptor[].fd
    var data = List[UInt8]()
    while True:
        if not descriptor[].owns and not readable(fd):
            return None
        if not data:
            data.resize(unsafe_uninit_length=Int(_limit(state[])))
        var count = read_at(fd, state[].position, data.unsafe_ptr(), len(data))
        if count == 0:
            _finishRead(loop, port, None)
            return None
        if count > 0:
            _advance(state[], count)
            data.shrink(count)
            return data^
        if -count == Int(EAGAIN):
            return None
        if -count != Int(EINTR):
            var error = failure("read", Int32(-count))
            _finishRead(loop, port, String(error))
            raise error^


def ended(port: Adoption) -> Bool:
    return port.port[].stream.state[].eof


def detach(port: Adoption):
    # Pending.close takes the token out of the loop.
    port.port[].signal = None


def pause(mut loop: Loop, port: Adoption, paused: Bool):
    port.port[].paused = paused
    if not paused:
        port.wake(loop)


def waitRead(mut loop: Loop, port: Adoption) raises -> Pending[NoneType]:
    port.check()
    var state = port.port[].stream.state
    if not port.port[].paused:
        if state[].eof or state[].data:
            return Pending[NoneType](NoneType())
        if not regular(port):
            return loop.readable(state[].descriptor.value()[].fd)
    return waitOpen(loop, port)


def startRead(port: Adoption, ahead: Bool) -> Bool:
    var state = port.port[].stream.state
    if port.port[].closed or port.port[].paused or state[].opening or state[].requested:
        return False
    if state[].data or state[].eof or state[].error or not regular(port):
        return False
    if ahead and (
        not state[].from_path or not port.port[].owns or not state[].descriptor.value()[].owns
        or state[].remaining == 0
    ):
        return False
    state[].requested = True
    return True


def readFileChunk(mut loop: Loop, port: Adoption) -> Pending[List[UInt8]]:
    var state = port.port[].stream.state
    var count = _limit(state[])
    return loop.work(Read(state[].descriptor.value(), state[].position, count))


def deliver(mut loop: Loop, port: Adoption, var data: List[UInt8], var error: Optional[String]):
    var state = port.port[].stream.state
    state[].requested = False
    if Bool(error) or len(data) == 0:
        _finishRead(loop, port, error^)
    else:
        _advance(state[], len(data))
        state[].data = data^
    port.wake(loop)


def checkWrite(port: Adoption) raises:
    port.check()
    if port.port[].stream.state[].ended:
        raise Error("ERR_STREAM_WRITE_AFTER_END: Write after end")


def writeFileChunk(mut loop: Loop, port: Adoption, var data: List[UInt8]) -> Pending[NoneType]:
    var state = port.port[].stream.state
    return loop.work(Write(state[].descriptor.value(), state[].position, data^))


def wroteFile(port: Adoption, count: UInt32):
    var state = port.port[].stream.state
    if state[].position:
        state[].position = state[].position.value() + Int64(count)


def writeSome(port: Adoption, data: Span[UInt8, _], offset: UInt32) raises -> UInt32:
    checkWrite(port)
    var state = port.port[].stream.state
    var descriptor = state[].descriptor.value()
    var bytes = data[Int(offset):]
    while True:
        var count: Int
        if descriptor[].socket:
            count = external_call["send", Int](descriptor[].fd, bytes.unsafe_ptr(), len(bytes), MSG_NOSIGNAL)
            if count < 0:
                count = -Int(errno())
        else:
            count = write_at(descriptor[].fd, state[].position, bytes)
        if count > 0:
            wroteFile(port, UInt32(count))
            return UInt32(count)
        if count == 0:
            raise failure("write", 5)
        if -count == Int(EAGAIN):
            return 0
        if -count != Int(EINTR):
            raise failure("write", Int32(-count))


def waitWrite(mut loop: Loop, port: Adoption) raises -> Pending[NoneType]:
    port.check()
    return loop.writable(port.port[].stream.state[].descriptor.value()[].fd)


def endWriting(mut loop: Loop, port: Adoption) raises:
    port.check()
    var state = port.port[].stream.state
    if state[].ended:
        return
    state[].ended = True
    if port.port[].owns:
        var descriptor = state[].descriptor.value()
        if descriptor[].socket:
            if external_call["shutdown", Int32](descriptor[].fd, Int32(1)) < 0:
                var code = errno()
                raise failure("shutdown", code)
        else:
            _releaseAutomatic(loop, port)


def closePort(mut loop: Loop, port: Adoption):
    if port.port[].closed:
        return
    port.port[].closed = True
    port.wake(loop)
    var state = port.port[].stream.state
    if state[].descriptor:
        loop.interrupt(state[].descriptor.value()[].fd)
        if port.port[].owns:
            state[].descriptor = None
