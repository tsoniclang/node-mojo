from std.ffi import external_call
from std.memory import ArcPointer
from ..stream.descriptor import Descriptor
from ..stream.native import NativeStream
from ..string_decoder import NativeDecoder
from ..system.errors import errno, failure
from ..system.write import write_all


struct ReadStreamHandle(ImplicitlyCopyable, Identifiable):
    var decoder: ArcPointer[NativeDecoder]

    def __init__(out self):
        self.decoder = ArcPointer(NativeDecoder("utf8"))

    def __is__(self, other: Self) -> Bool:
        return self.decoder is other.decoder

    def stream(self) raises -> NativeStream:
        return NativeStream.opened(Descriptor.inspect(0, False))

    def decodeWrite(self, data: Span[UInt8, _]) -> String:
        return self.decoder[].read(data, False)

    def decodeEnd(self) -> String:
        var empty = List[UInt8]()
        return self.decoder[].read(Span(empty), True)


def outputStream(fd: Int32) raises -> NativeStream:
    return NativeStream.opened(Descriptor.inspect(fd, False))


def writeDescriptor(fd: Int32, text: String) raises:
    var code = write_all(fd, text.as_bytes())
    if code:
        raise failure("write", code)


def isTerminal(fd: Int32) -> Bool:
    return external_call["isatty", Int32](fd) == 1


def terminalSize(fd: Int32) -> Optional[UInt32]:
    var window = Array[UInt16, 4](fill=0)
    if external_call["ioctl", Int32, num_fixed_args=2](fd, UInt(0x5413), Pointer(to=window)) != 0:
        return None
    return UInt32(window[0]) << 16 | UInt32(window[1])


# Linux x86-64 termios. Retain the original block including control characters and speeds.
comptime Termios = Array[UInt32, 15]


struct Terminal(Defaultable, Movable):
    var saved: Optional[Termios]

    def __init__(out self):
        self.saved = None

    def __deinit__(deinit self):
        if self.saved:
            var previous = self.saved.take()
            _ = external_call["tcsetattr", Int32](Int32(0), Int32(0), Pointer(to=previous))


def stdinIsRaw(mut terminal: Terminal) -> Bool:
    return Bool(terminal.saved)


def setStdinRawMode(mut terminal: Terminal, enabled: Bool) raises:
    if enabled == Bool(terminal.saved):
        return
    var mode: Termios
    var previous = Termios(fill=0)
    if enabled:
        if external_call["tcgetattr", Int32](Int32(0), Pointer(to=previous)) != 0:
            var code = errno()
            raise failure("tcgetattr", code)
        mode = previous.copy()
        external_call["cfmakeraw", NoneType](Pointer(to=mode))
        # Node's input mode preserves terminal output processing.
        mode[1] = previous[1]
    else:
        mode = terminal.saved.value().copy()
    if external_call["tcsetattr", Int32](Int32(0), Int32(0), Pointer(to=mode)) != 0:
        var code = errno()
        raise failure("tcsetattr", code)
    if enabled:
        terminal.saved = previous^
    else:
        terminal.saved = None
