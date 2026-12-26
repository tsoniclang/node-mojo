from std.sys.info import CompilationTarget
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


comptime _TIOCGWINSZ = UInt(0x5413) if CompilationTarget.is_linux() else UInt(0x40087468)


def terminalSize(fd: Int32) -> Optional[UInt32]:
    var window = Array[UInt16, 4](fill=0)
    if external_call["ioctl", Int32, num_fixed_args=2](fd, _TIOCGWINSZ, Pointer(to=window)) != 0:
        return None
    return UInt32(window[0]) << 16 | UInt32(window[1])
