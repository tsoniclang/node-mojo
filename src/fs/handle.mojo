from std.ffi import external_call
from std.memory import ArcPointer
from tsonic_runtime.inbox import Lock
from tsonic_runtime.loop import Loop
from tsonic_runtime.task import Pending, Sender, Work
from .file import O_APPEND, O_CREAT, O_RDONLY, O_TRUNC, O_WRONLY, info_of, open_path
from ..console.pipe import write_once
from ..system.errors import EINTR, errno, failure
from . import snapshot


def _flags(flags: String) raises -> Int32:
    comptime read_write = Int32(2)
    comptime sync = Int32(0o4010000)
    comptime exclusive = Int32(0o200)
    comptime writing = O_CREAT | O_TRUNC
    comptime appending = O_CREAT | O_APPEND
    if flags == "r":
        return O_RDONLY
    if flags == "r+":
        return read_write
    if flags == "rs" or flags == "sr":
        return sync | O_RDONLY
    if flags == "rs+" or flags == "sr+":
        return sync | read_write
    if flags == "w":
        return writing | O_WRONLY
    if flags == "w+":
        return writing | read_write
    if flags == "wx" or flags == "xw":
        return writing | exclusive | O_WRONLY
    if flags == "wx+" or flags == "xw+":
        return writing | exclusive | read_write
    if flags == "a":
        return appending | O_WRONLY
    if flags == "a+":
        return appending | read_write
    if flags == "ax" or flags == "xa":
        return appending | exclusive | O_WRONLY
    if flags == "ax+" or flags == "xa+":
        return appending | exclusive | read_write
    if flags == "as" or flags == "sa":
        return appending | sync | O_WRONLY
    if flags == "as+" or flags == "sa+":
        return appending | sync | read_write
    raise Error("ERR_INVALID_ARG_VALUE: Unknown file open flag ", flags)


def _read(fd: Int32, position: Optional[Int64], dest: Pointer[UInt8, _], count: Int) raises -> UInt32:
    if count == 0:
        return 0
    while True:
        var size: Int
        if position:
            size = external_call["pread", Int](fd, dest, count, position.value())
        else:
            size = external_call["read", Int](fd, dest, count)
        if size >= 0:
            return UInt32(size)
        var code = errno()
        if code != EINTR:
            raise failure("read", code)


def _write(fd: Int32, position: Optional[Int64], data: Span[UInt8, _]) raises -> UInt32:
    if not data:
        return 0
    while True:
        var sent: Int
        if position:
            sent = external_call["pwrite", Int](fd, data.unsafe_ptr(), len(data), position.value())
            if sent < 0:
                sent = -Int(errno())
        else:
            var vectors: Array[Int, 2] = [Int(data.unsafe_ptr()), len(data)]
            sent = write_once(fd, Span(vectors), 1)
        if sent >= 0:
            return UInt32(sent)
        if -sent != Int(EINTR):
            raise failure("write", Int32(-sent))


def _notify(var sender: Sender[NoneType], code: Int32):
    if code:
        sender^.fail(String(failure("close", code)))
    else:
        sender^.send(NoneType())


struct _Result(Movable):
    var lock: Lock
    var senders: List[Sender[NoneType]]
    var code: Optional[Int32]

    def __init__(out self):
        self.lock = Lock()
        self.senders = []
        self.code = None


def _complete(var result: ArcPointer[_Result], code: Int32):
    result[].lock.enter()
    result[].code = code
    var senders = List[Sender[NoneType]]()
    swap(result[].senders, senders)
    result[].lock.leave()
    while len(senders) > 0:
        _notify(senders.pop(), code)


def _wait(mut loop: Loop, var result: ArcPointer[_Result]) -> Pending[NoneType]:
    var pending = Pending[NoneType](loop)
    var sender = pending.sender(loop)
    result[].lock.enter()
    if result[].code:
        var code = result[].code.value()
        result[].lock.leave()
        _notify(sender^, code)
    else:
        result[].senders.append(sender^)
        result[].lock.leave()
    return pending^


# Only workers that have already been admitted hold this object after close.
struct _Descriptor(Movable):
    var fd: Int32
    var result: Optional[ArcPointer[_Result]]

    def __init__(out self, fd: Int32):
        self.fd = fd
        self.result = None

    def finish(mut self) -> Int32:
        var code = Int32(0)
        if external_call["close", Int32](self.fd) != 0:
            code = errno()
        self.fd = -1
        if self.result:
            _complete(self.result.take(), code)
        return code

    def __deinit__(deinit self):
        if self.fd >= 0:
            _ = self.finish()


comptime _Lease = Optional[ArcPointer[_Descriptor]]


def _descriptor(active: _Lease) raises -> Int32:
    if not active:
        raise Error("EBADF: The file handle is closed")
    return active.value()[].fd


# The slot itself is accessed only on the program thread.
struct _Slot(Movable):
    var active: _Lease
    var closing: Optional[ArcPointer[_Result]]

    def __init__(out self, fd: Int32):
        self.active = ArcPointer(_Descriptor(fd))
        self.closing = None


@fieldwise_init
struct _Close(Work):
    comptime Result = NoneType
    var descriptor: ArcPointer[_Descriptor]

    def run(deinit self) raises -> NoneType:
        var code = self.descriptor[].finish()
        if code:
            raise failure("close", code)
        return NoneType()


@fieldwise_init
struct _Open(Work):
    comptime Result = FileHandleHandle
    var path: String
    var flags: String
    var has_mode: Bool
    var mode: UInt32

    def run(deinit self) raises -> Self.Result:
        return FileHandleHandle.open(self.path, self.flags, self.has_mode, self.mode)


@fieldwise_init
struct _Read(Work):
    comptime Result = List[UInt8]
    var active: _Lease
    var position: Optional[Int64]
    var length: UInt32

    def run(deinit self) raises -> Self.Result:
        return self._run()

    def _run(self) raises -> Self.Result:
        var fd = _descriptor(self.active)
        var data = List[UInt8]()
        data.resize(unsafe_uninit_length=Int(self.length))
        var n = _read(fd, self.position, data.unsafe_ptr(), len(data))
        data.shrink(Int(n))
        return data^


@fieldwise_init
struct _Write(Work):
    comptime Result = UInt32
    var active: _Lease
    var position: Optional[Int64]
    var data: List[UInt8]

    def run(deinit self) raises -> UInt32:
        return self._run()

    def _run(self) raises -> UInt32:
        return _write(_descriptor(self.active), self.position, Span(self.data))


@fieldwise_init
struct _WriteText(Work):
    comptime Result = UInt32
    var active: _Lease
    var position: Optional[Int64]
    var data: String

    def run(deinit self) raises -> UInt32:
        return self._run()

    def _run(self) raises -> UInt32:
        return _write(_descriptor(self.active), self.position, self.data.as_bytes())


@fieldwise_init
struct _Stat(Work):
    comptime Result = Array[Int64, 4]
    var active: _Lease

    def run(deinit self) raises -> Self.Result:
        return self._run()

    def _run(self) raises -> Self.Result:
        return snapshot(info_of(_descriptor(self.active), ""))


@fieldwise_init
struct _Truncate(Work):
    comptime Result = NoneType
    var active: _Lease
    var length: Int64

    def run(deinit self) raises -> NoneType:
        return self._run()

    def _run(self) raises -> NoneType:
        if external_call["ftruncate", Int32](_descriptor(self.active), Int(self.length)) != 0:
            var code = errno()
            raise failure("ftruncate", code)
        return NoneType()


@fieldwise_init
struct _Sync(Work):
    comptime Result = NoneType
    var active: _Lease

    def run(deinit self) raises -> NoneType:
        return self._run()

    def _run(self) raises -> NoneType:
        if external_call["fsync", Int32](_descriptor(self.active)) != 0:
            var code = errno()
            raise failure("fsync", code)
        return NoneType()


struct FileHandleHandle(Movable):
    var _slot: ArcPointer[_Slot]

    def __init__(out self, fd: Int32):
        self._slot = ArcPointer(_Slot(fd))

    @staticmethod
    def open(path: String, flags: String, has_mode: Bool, mode: UInt32) raises -> FileHandleHandle:
        return FileHandleHandle(open_path(path, _flags(flags), Int32(mode) if has_mode else Int32(0o666)))

    @staticmethod
    def openTask(mut loop: Loop, path: String, flags: String, has_mode: Bool, mode: UInt32) -> Pending[FileHandleHandle]:
        return loop.work(_Open(path, flags, has_mode, mode))

    def isClosed(self) -> Bool:
        return not self._slot[].active

    def read(self, position: Optional[Int64], buffer: Span[UInt8, MutUnsafeAnyOrigin]) raises -> UInt32:
        return _read(_descriptor(self._slot[].active), position, buffer.unsafe_ptr(), len(buffer))

    def readAsync(self, mut loop: Loop, position: Optional[Int64], length: UInt32) -> Pending[List[UInt8]]:
        return loop.work(_Read(self._slot[].active, position, length))

    def write(self, data: Span[UInt8, _], position: Optional[Int64]) raises -> UInt32:
        return _write(_descriptor(self._slot[].active), position, data)

    def writeAsync(self, mut loop: Loop, var data: List[UInt8], position: Optional[Int64]) -> Pending[UInt32]:
        return loop.work(_Write(self._slot[].active, position, data^))

    def writeText(self, data: String, position: Optional[Int64]) raises -> UInt32:
        return _write(_descriptor(self._slot[].active), position, data.as_bytes())

    def writeTextAsync(self, mut loop: Loop, var data: String, position: Optional[Int64]) -> Pending[UInt32]:
        return loop.work(_WriteText(self._slot[].active, position, data^))

    def statAsync(self, mut loop: Loop) -> Pending[Array[Int64, 4]]:
        return loop.work(_Stat(self._slot[].active))

    def truncateAsync(self, mut loop: Loop, length: Int64) -> Pending[NoneType]:
        return loop.work(_Truncate(self._slot[].active, length))

    def syncAsync(self, mut loop: Loop) -> Pending[NoneType]:
        return loop.work(_Sync(self._slot[].active))

    def closeSync(self) raises:
        var slot = self._slot
        if slot[].active:
            var current = slot[].active.take()
            if current.count() == 1:
                var code = current[].finish()
                if code:
                    raise failure("close", code)
            else:
                slot[].closing = ArcPointer(_Result())
                current[].result = slot[].closing

    def closeAsync(self, mut loop: Loop) -> Pending[NoneType]:
        var slot = self._slot
        if slot[].active:
            var current = slot[].active.take()
            slot[].closing = ArcPointer(_Result())
            current[].result = slot[].closing
            if current.count() == 1:
                return loop.work(_Close(current^))
        if not slot[].closing:
            return Pending[NoneType](NoneType())
        return _wait(loop, slot[].closing.value())

    def closeQuietly(self):
        try:
            self.closeSync()
        except:
            pass
