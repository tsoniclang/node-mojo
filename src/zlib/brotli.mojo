from ..system.libraries import BROTLIENC
from std.ffi import OwnedDLHandle, RTLD
from std.os import abort
from ..streams.input import CodecInput


struct BrotliEncoder(Movable):
    var library: OwnedDLHandle
    var state: Int
    var chunk: Int
    var input: CodecInput

    def __init__(
        out self,
        quality: Optional[Int32],
        mode: Optional[Int32],
        window: Optional[Int32],
        chunk: UInt32,
    ) raises:
        if chunk == 0:
            raise Error("ERR_OUT_OF_RANGE: Invalid Brotli chunk size")
        var owner: OwnedDLHandle
        try:
            owner = OwnedDLHandle(BROTLIENC, RTLD.NOW | RTLD.NODELETE)
        except:
            raise Error(String("Brotli compression requires ", BROTLIENC))
        _ = owner.get_function[Int32]("BrotliEncoderCompressStream")
        _ = owner.get_function[Int32]("BrotliEncoderIsFinished")
        var create = owner.get_function[Int]("BrotliEncoderCreateInstance")
        var configure = owner.get_function[Int32]("BrotliEncoderSetParameter")
        var destroy = owner.get_function[NoneType]("BrotliEncoderDestroyInstance")
        var state = create(Int(0), Int(0), Int(0))
        if not state:
            raise Error("Cannot allocate Brotli encoder")
        if quality:
            if configure(state, Int32(1), UInt32(quality.value())) == 0:
                destroy(state)
                raise Error("Invalid Brotli quality")
        if mode:
            if configure(state, Int32(0), UInt32(mode.value())) == 0:
                destroy(state)
                raise Error("Invalid Brotli mode")
        if window:
            if configure(state, Int32(2), UInt32(window.value())) == 0:
                destroy(state)
                raise Error("Invalid Brotli window")
        self.library = owner^
        self.state = state
        self.chunk = Int(chunk)
        self.input = CodecInput()

    def __deinit__(deinit self):
        try:
            self._close()
        except:
            abort()

    def _close(self) raises:
        var release = self.library.get_function[NoneType]("BrotliEncoderDestroyInstance")
        release(self.state)

    def pull(mut self, data: Span[UInt8, _]) raises -> Optional[List[UInt8]]:
        if not self.input.ready():
            return None
        var compress = self.library.get_function[Int32]("BrotliEncoderCompressStream")
        var finished = self.library.get_function[Int32]("BrotliEncoderIsFinished")
        ref input = self.input
        var available = len(data) - input.offset
        var source = data.unsafe_ptr().unsafe_offset(input.offset)
        var buffer = List[UInt8](unsafe_uninit_length=self.chunk)
        var room = self.chunk
        var dest = buffer.unsafe_ptr()
        var operation = Int32(0)
        if input.final:
            operation = Int32(2)
        var status = compress(self.state, operation, Pointer(to=available),
                              Pointer(to=source), Pointer(to=room),
                              Pointer(to=dest), Int(0))
        if status == 0:
            raise Error("Brotli compression failed")
        var written = self.chunk - room
        input.offset = len(data) - available
        if input.final:
            if finished(self.state) != 0:
                input.consumed(True)
        elif not available and room != 0:
            input.consumed(False)
        if not written:
            if input.pending:
                raise Error("Brotli encoder made no progress")
            return None
        buffer.shrink(written)
        return buffer^
