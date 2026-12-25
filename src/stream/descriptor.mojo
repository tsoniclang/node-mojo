from std.ffi import external_call
from std.memory import ArcPointer
from tsonic_runtime.task import Work
from ..fs.file import close_descriptor, info_of, mode_of
from ..fs.handle import _read, _write
from ..system.errors import EINTR, errno, failure


# A wait and each admitted worker keep the same open file description alive.
@fieldwise_init
struct Descriptor(Movable):
    var fd: Int32
    var owns: Bool
    var regular: Bool
    var socket: Bool

    @staticmethod
    def inspect(fd: Int32, owns: Bool) raises -> Self:
        var mode = mode_of(info_of(fd, "")) & 0o170000
        if owns and mode == 0o010000:
            var flags = external_call["fcntl", Int32, num_fixed_args=2](fd, Int32(3))
            if flags < 0 or external_call["fcntl", Int32, num_fixed_args=2](fd, Int32(4), flags | Int32(2048)) < 0:
                var code = errno()
                raise failure("fcntl", code)
        return Self(fd, owns, mode == 0o100000, mode == 0o140000)

    def __deinit__(deinit self):
        if self.owns:
            close_descriptor(self.fd)


@fieldwise_init
struct _Poll(TrivialRegisterPassable):
    var fd: Int32
    var events: Int16
    var found: Int16


def readable(fd: Int32) raises -> Bool:
    var item = _Poll(fd, 1, 0)
    while True:
        var result = external_call["poll", Int32](Pointer(to=item), UInt(1), Int32(0))
        if result >= 0:
            return result != 0
        var code = errno()
        if code != EINTR:
            raise failure("poll", code)


@fieldwise_init
struct Read(Work):
    comptime Result = List[UInt8]
    var file: ArcPointer[Descriptor]
    var position: Optional[Int64]
    var count: UInt32

    def run(deinit self) raises -> Self.Result:
        return self._run()

    def _run(self) raises -> Self.Result:
        var data = List[UInt8]()
        data.resize(unsafe_uninit_length=Int(self.count))
        var actual = _read(self.file[].fd, self.position, data.unsafe_ptr(), len(data))
        data.shrink(Int(actual))
        return data^


@fieldwise_init
struct Write(Work):
    comptime Result = NoneType
    var file: ArcPointer[Descriptor]
    var position: Optional[Int64]
    var data: List[UInt8]

    def run(deinit self) raises -> NoneType:
        return self._run()

    def _run(self) raises -> NoneType:
        var offset = 0
        while offset < len(self.data):
            var position = self.position
            if position:
                position = position.value() + Int64(offset)
            var sent = _write(self.file[].fd, position, Span(self.data)[offset:])
            if sent == 0:
                raise failure("write", 5)
            offset += Int(sent)
        return NoneType()
