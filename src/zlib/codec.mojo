from std.utils import Variant
from ..streams.compression import DeflateOptions, DeflateCodec
from ..streams.brotli import BrotliCodec
from .brotli import BrotliEncoder
from .zstd import ZstdCodec


struct Settings(Movable):
    var method: String
    var chunk: UInt32
    var maximum: Int
    var level: Optional[Int32]
    var strategy: Optional[Int32]
    var window: Optional[Int32]
    var memory: Optional[Int32]
    var quality: Optional[Int32]
    var mode: Optional[Int32]
    var flush: Optional[Int32]
    var finish: Optional[Int32]

    def __init__(out self, method: String, chunk: Optional[UInt32], maximum: Optional[Int64]):
        self.method = method.copy()
        self.chunk = chunk.value() if chunk else UInt32(16384)
        self.maximum = min(Int(maximum.value()), 4294967295) if maximum else 4294967295
        self.level = None
        self.strategy = None
        self.window = None
        self.memory = None
        self.quality = None
        self.mode = None
        self.finish = None
        self.flush = None

    def tune(mut self, level: Optional[Int32], strategy: Optional[Int32], window: Optional[Int32], memory: Optional[Int32]):
        self.level = level
        self.strategy = strategy
        self.window = window
        self.memory = memory

    def framing(mut self, quality: Optional[Int32], mode: Optional[Int32], finish: Optional[Int32], flush: Optional[Int32]):
        self.quality = quality
        self.mode = mode
        self.finish = finish
        self.flush = flush


def checked(value: Optional[Int32], low: Int32, high: Int32, fallback: Int32) raises -> Int32:
    if not value:
        return fallback
    var n = value.value()
    if n < low or n > high:
        raise Error(String("ERR_OUT_OF_RANGE: Expected a number between ", low, " and ", high))
    return n


def zlib_settings(options: Settings) raises -> DeflateOptions:
    ref name = options.method
    var raw = name == "inflateRaw" or name == "deflateRaw"
    var gunzip = name == "gunzip"
    var unzip = name == "unzip"
    var read = gunzip or unzip or name == "inflate" or name == "inflateRaw"
    var bits: Int32
    if read and not raw and (not options.window or options.window.value() == 0):
        bits = 0
    else:
        bits = checked(options.window, Int32(9 if name == "gzip" else 8), 15, 15)
    if raw:
        if not read and bits == 8:
            bits = 9
        bits = -bits
    elif gunzip or name == "gzip":
        bits += 16
    elif unzip:
        bits += 32
    elif name != "inflate" and name != "deflate":
        raise Error("ERR_INVALID_ARG_VALUE: The compression method is not supported")
    var config = DeflateOptions(bits, read, gunzip)
    config.level = checked(options.level, -1, 9, -1)
    config.strategy = checked(options.strategy, 0, 4, 0)
    config.memory = checked(options.memory, 1, 9, 8)
    config.flush = checked(options.flush, 0, 5, 0)
    config.finish = checked(options.finish, 0, 5, 4)
    config.chunk = Int(options.chunk)
    config.strict = False
    return config^


comptime Filter = Variant[DeflateCodec, BrotliCodec, BrotliEncoder, ZstdCodec]


def open_codec(settings: Settings) raises -> Filter:
    ref name = settings.method
    if name == "brotliCompress":
        return Filter(BrotliEncoder(settings.quality, settings.mode, settings.window, settings.chunk))
    if name == "brotliDecompress":
        return Filter(BrotliCodec(settings.chunk))
    if name == "zstdCompress" or name == "zstdDecompress":
        return Filter(ZstdCodec(name == "zstdDecompress", settings.level, settings.chunk))
    return Filter(DeflateCodec(zlib_settings(settings)))


struct Engine(Movable):
    var codec: Filter
    var supplied: Bool
    var detect: Bool

    def __init__(out self, options: Settings, supplied: Bool, dictionary: Span[UInt8, _]) raises:
        var codec = open_codec(options)
        if supplied and codec.isa[DeflateCodec]():
            ref stream = codec[DeflateCodec]
            if (not stream.options.decompress and stream.options.window <= 15) or stream.options.window < 0:
                stream.dictionary(dictionary)
        self.codec = codec^
        self.supplied = supplied
        self.detect = options.method == "unzip"

    def begin(mut self, data: Span[UInt8, _], finish: Bool) raises:
        if self.codec.isa[DeflateCodec]():
            ref stream = self.codec[DeflateCodec]
            if not stream.input.ended:
                if self.detect and data:
                    stream.options.members = data[0] == 0x1f
                    self.detect = False
                stream.input.begin(len(data), finish)
        elif self.codec.isa[BrotliCodec]():
            ref decoder = self.codec[BrotliCodec]
            if not decoder.input.ended:
                decoder.input.begin(len(data), finish)
        elif self.codec.isa[BrotliEncoder]():
            self.codec[BrotliEncoder].input.begin(len(data), finish)
        else:
            ref zstd = self.codec[ZstdCodec]
            if not zstd.input.ended:
                zstd.input.begin(len(data), finish)

    def next(mut self, data: Span[UInt8, _], dictionary: Span[UInt8, _]) raises -> Optional[List[UInt8]]:
        if self.codec.isa[DeflateCodec]():
            return self.codec[DeflateCodec].pull(data, dictionary, self.supplied)
        elif self.codec.isa[BrotliCodec]():
            return self.codec[BrotliCodec].pull(data)
        elif self.codec.isa[BrotliEncoder]():
            return self.codec[BrotliEncoder].pull(data)
        else:
            return self.codec[ZstdCodec].pull(data)


def whole(options: Settings, data: Span[UInt8, _], supplied: Bool, dictionary: Span[UInt8, _]) raises -> List[UInt8]:
    var engine = Engine(options, supplied, dictionary)
    engine.begin(data, True)
    var result = List[UInt8]()
    while True:
        var block = engine.next(data, dictionary)
        if not block:
            return result^
        if len(block.value()) > options.maximum - len(result):
            raise Error("ERR_BUFFER_TOO_LARGE: The buffer exceeds maxOutputLength")
        if result:
            result.extend(block.take())
        else:
            result = block.take()
