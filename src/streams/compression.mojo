# LP64 z_stream. zlib verifies the structure size at initialization.
from std.ffi import OwnedDLHandle, RTLD
from std.memory import ArcPointer
from std.os import abort
from std.sys import size_of
from .input import CodecInput
from ..system.libraries import Z


@fieldwise_init
struct _Stream(TrivialRegisterPassable):
    var next_in: Int
    var avail_in: UInt32
    var total_in: UInt64
    var next_out: Int
    var avail_out: UInt32
    var total_out: UInt64
    var message: Int
    var state: Int
    var zalloc: Int
    var zfree: Int
    var opaque: Int
    var data_type: Int32
    var adler: UInt64
    var reserved: UInt64


comptime _END = Int32(1)
comptime _NEED = Int32(2)
comptime _BUFFER = Int32(-5)
comptime _FINISH = Int32(4)


struct DeflateOptions(Copyable):
    var window: Int32
    var level: Int32
    var memory: Int32
    var strategy: Int32
    var chunk: Int
    var flush: Int32
    var finish: Int32
    var decompress: Bool
    var members: Bool
    var strict: Bool

    def __init__(out self, window: Int32, decompress: Bool, members: Bool):
        self.window = window
        self.level = -1
        self.memory = 8
        self.strategy = 0
        self.chunk = 65536
        self.flush = 0
        self.finish = _FINISH
        self.decompress = decompress
        self.members = members
        self.strict = True


struct DeflateCodec(Movable):
    var library: OwnedDLHandle
    var stream: ArcPointer[_Stream]
    var options: DeflateOptions
    var input: CodecInput
    var boundary: Bool
    var padding: Bool

    def __init__(out self, var options: DeflateOptions) raises:
        if options.members and (options.window < 16 or not options.decompress):
            raise Error("Multiple members require a gzip decoder")
        var library = OwnedDLHandle(Z, RTLD.NOW | RTLD.NODELETE)
        var version = library.get_function[Int]("zlibVersion")
        var name = String("inflate" if options.decompress else "deflate")
        _ = library.get_function[Int32](name)
        _ = library.get_function[Int32](name + "End")
        var start = library.get_function[Int32](name + "Init2_")
        # The native state keeps a back pointer to the stream.
        var stream = ArcPointer(_Stream(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
        var size = Int32(size_of[_Stream]())
        var status: Int32
        if options.decompress:
            status = start(Pointer(to=stream[]), options.window, version(), size)
        else:
            status = start(Pointer(to=stream[]), options.level, Int32(8), options.window,
                           options.memory, options.strategy, version(), size)
        if status != 0:
            raise Error(String("Z_STREAM_ERROR: zlib initialization failed: ", status))
        self.stream = stream^
        self.library = library^
        self.options = options^
        self.input = CodecInput()
        self.boundary = False
        self.padding = False

    def __deinit__(deinit self):
        try:
            self._close()
        except:
            abort()

    def _close(self) raises:
        # Keep the library and its state borrowed through the final call.
        var name = String("inflateEnd" if self.options.decompress else "deflateEnd")
        var end = self.library.get_function[Int32](name)
        # An unfinished deflate reports discarded data even on ordinary cancellation.
        _ = end(Pointer(to=self.stream[]))

    def dictionary(self, data: Span[UInt8, _]) raises:
        var name = String("inflate" if self.options.decompress else "deflate") + "SetDictionary"
        var install = self.library.get_function[Int32](name)
        var status = install(Pointer(to=self.stream[]), data.unsafe_ptr(), UInt32(len(data)))
        if status != 0:
            raise Error("Z_NEED_DICT: Bad dictionary")

    def _another(mut self, byte: UInt8) raises -> Bool:
        if byte == 0:
            self.padding = True
            self.input.consumed(True)
            return False
        var reset = self.library.get_function[Int32]("inflateReset")
        if reset(Pointer(to=self.stream[])) != 0:
            raise Error("Z_STREAM_ERROR: Cannot reset gzip inflater")
        self.boundary = False
        return True

    def pull(mut self, data: Span[UInt8, _], dictionary: Span[UInt8, _], supplied: Bool) raises -> Optional[List[UInt8]]:
        if not self.input.ready():
            return None
        if self.boundary and not data:
            self.input.consumed(True)
            return None
        var name = String("inflate" if self.options.decompress else "deflate")
        var call = self.library.get_function[Int32](name)
        var mode = self.options.finish if self.input.final else self.options.flush
        var size = self.options.chunk
        var block = List[UInt8](unsafe_uninit_length=size)
        while True:
            if self.boundary and not self._another(data[self.input.offset]):
                return None
            ref stream = self.stream[]
            ref input = self.input
            var before = len(data) - input.offset
            stream.next_in = Int(data.unsafe_ptr().unsafe_offset(input.offset)) if before else 0
            stream.avail_in = UInt32(before)
            stream.next_out = Int(block.unsafe_ptr())
            stream.avail_out = UInt32(size)
            var status = call(Pointer(to=stream), mode)
            stream.next_in = 0
            stream.next_out = 0
            var count = size - Int(stream.avail_out)
            var consumed = before - Int(stream.avail_in)
            input.offset += consumed
            if status == _END:
                if stream.avail_in and not self.options.members and self.options.strict:
                    raise Error("Unexpected bytes after compressed data")
                self.boundary = self.options.members
                if not self.boundary or not stream.avail_in:
                    input.consumed(not self.boundary or input.final)
            elif status == _NEED:
                if not supplied:
                    raise Error("Z_NEED_DICT: Missing dictionary")
                self.dictionary(dictionary)
            elif status != 0 and status != _BUFFER:
                self._error(status)
            elif not stream.avail_in and mode != _FINISH and count < size:
                input.consumed(input.final)
            elif not consumed and not count:
                if self.options.strict:
                    raise Error("Incomplete compressed data")
                raise Error("Z_BUF_ERROR: unexpected end of file")
            if count:
                block.shrink(count)
                return block^
            if not input.pending:
                return None

    def _error(self, status: Int32) raises:
        if self.options.strict:
            raise Error(String("Invalid compressed data: ", status))
        if status == -3:
            raise Error("Z_DATA_ERROR: invalid compressed data")
        if status == -4:
            raise Error("Z_MEM_ERROR: insufficient memory")
        raise Error("Z_STREAM_ERROR: invalid stream state")


@fieldwise_init
struct _WebCodec(Movable):
    var codec: DeflateCodec
    var data: List[UInt8]

    def put(mut self, var data: List[UInt8], finish: Bool) raises:
        if not self.codec.padding:
            self.codec.input.begin(len(data), finish)
            self.data = data^

    def next(mut self) raises -> Optional[List[UInt8]]:
        try:
            var empty = List[UInt8]()
            var value = self.codec.pull(Span(self.data), Span(empty), False)
            if not self.codec.input.pending:
                self.data = []
            return value^
        except problem:
            self.codec.input.fail(String(problem))
            self.data = []
            raise problem^


@fieldwise_init
struct NativeCodec(ImplicitlyCopyable, Identifiable):
    var state: ArcPointer[_WebCodec]

    def __is__(self, other: Self) -> Bool:
        return self.state is other.state


def nativeCodec(window: Int32, decompress: Bool, members: Bool = False) raises -> NativeCodec:
    return NativeCodec(ArcPointer(_WebCodec(DeflateCodec(DeflateOptions(window, decompress, members)), [])))


def nativePut(codec: NativeCodec, var data: List[UInt8], finish: Bool) raises:
    codec.state[].put(data^, finish)


def nativeNext(codec: NativeCodec) raises -> Optional[List[UInt8]]:
    return codec.state[].next()
