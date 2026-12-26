from .inotify import Watching
from std.ffi import OwnedDLHandle, RTLD, external_call
from std.memory import ArcPointer
from std.os import abort
from tsonic_runtime.inbox import Lock
from tsonic_runtime.kqueue import Event, add, change, clear, events, queue, trigger, user
from ..system.descriptor import close_descriptor, open_path
from ..system.errno import EINTR
from ..system.errors import errno, failure, path_failure
from ..text.cstring import copied
from . import fullPath
from .tree import is_folder

comptime _FILE = Int16(-4)
comptime _RENAME = UInt32(0x100 | 0x200 | 0x800 | 0x20)
comptime _CHANGE = UInt32(0x400 | 0x1000 | 0x2000 | 0x4000 | 0x8000)


@fieldwise_init
struct _Item(Movable):
    var path: String
    var flags: UInt32


struct _Inbox(Movable):
    var lock: Lock
    var fd: Int32
    var items: List[_Item]
    var overflow: Bool

    def __init__(out self, fd: Int32):
        self.lock = Lock()
        self.fd = fd
        self.items = []
        self.overflow = False


def _receive(stream: Int, context: Int, count: Int, paths: Int, flags: Int, ids: Int) abi("C"):
    var box = Pointer[_Inbox, MutUnsafeAnyOrigin](unsafe_from_address=context)
    var names = Pointer[Int, ImmUnsafeAnyOrigin](unsafe_from_address=paths)
    var bits = Pointer[UInt32, ImmUnsafeAnyOrigin](unsafe_from_address=flags)
    box[].lock.enter()
    for i in range(count):
        var mask = bits[unsafe_offset=i]
        if mask & 7:
            box[].overflow = True
            break
        box[].items.append(_Item(copied(names[unsafe_offset=i]), mask))
    while change(box[].fd, Event(0, user, 0, trigger)) == EINTR:
        pass
    box[].lock.leave()


def _barrier(context: Int) abi("C"):
    pass


def _stream(lib: OwnedDLHandle, root: String, context: Int) raises -> Int:
    var cf = OwnedDLHandle("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", RTLD.NOW | RTLD.NODELETE)
    var release = cf.get_function[NoneType]("CFRelease")
    var string = cf.get_function[Int]("CFStringCreateWithBytes")
    var array = cf.get_function[Int]("CFArrayCreate")
    var make = lib.get_function[Int]("FSEventStreamCreate")
    var bytes = root.as_bytes()
    var callbacks = cf.get_symbol[NoneType]("kCFTypeArrayCallBacks")
    if not callbacks:
        raise Error("EIO: Missing CoreFoundation symbol kCFTypeArrayCallBacks")
    var path = string(Int(0), bytes.unsafe_ptr(), len(bytes), UInt32(0x08000100), UInt8(0))
    if not path:
        raise Error("EINVAL: Invalid watch path")
    try:
        var paths = array(Int(0), Pointer(to=path), Int(1), Int(callbacks.value()))
        if not paths:
            raise Error("ENOMEM: Cannot allocate watch paths")
        try:
            var fields = Array[Int, 5](fill=0)
            fields[1] = context
            var callback = _receive
            return make(Int(0), Pointer(to=callback).unsafe_bitcast[Int]()[], fields.unsafe_ptr(),
                        paths, UInt64.max, Float64(0.01), UInt32(0x16))
        finally:
            release(paths)
    finally:
        release(path)


struct _Folder(Movable):
    var library: OwnedDLHandle
    var serial: Int
    var stream: Int
    var started: Bool
    var inbox: ArcPointer[_Inbox]
    var root: String
    var recursive: Bool
    var batch: List[_Item]
    var position: Int

    def __init__(out self, fd: Int32, root: String, recursive: Bool) raises:
        self.library = OwnedDLHandle("/System/Library/Frameworks/CoreServices.framework/CoreServices", RTLD.NOW | RTLD.NODELETE)
        self.inbox = ArcPointer(_Inbox(fd))
        self.root = root
        self.recursive = recursive
        self.stream = 0
        self.started = False
        self.serial = 0
        self.batch = []
        self.position = 0

    def begin(mut self) raises:
        var bind = self.library.get_function[NoneType]("FSEventStreamSetDispatchQueue")
        var start = self.library.get_function[UInt8]("FSEventStreamStart")
        _ = self.library.get_function[NoneType]("FSEventStreamStop")
        _ = self.library.get_function[NoneType]("FSEventStreamInvalidate")
        _ = self.library.get_function[NoneType]("FSEventStreamRelease")
        self.serial = external_call["dispatch_queue_create", Int]("tsonic.fs\0".as_bytes().unsafe_ptr(), Int(0))
        if not self.serial:
            raise Error("ENOMEM: Cannot allocate watch queue")
        self.stream = _stream(self.library, self.root, Int(Pointer(to=self.inbox[])))
        if not self.stream:
            raise Error("EIO: Cannot create FSEvents stream")
        bind(self.stream, self.serial)
        self.started = start(self.stream) != 0
        if not self.started:
            raise Error("EIO: Cannot start FSEvents stream")

    def __deinit__(deinit self):
        if self.stream:
            try:
                if self.started:
                    self.library.get_function[NoneType]("FSEventStreamStop")(self.stream)
                self.library.get_function[NoneType]("FSEventStreamInvalidate")(self.stream)
                self.library.get_function[NoneType]("FSEventStreamRelease")(self.stream)
            except:
                abort("Lost FSEvents cleanup symbols")
        if self.serial:
            var done = _barrier
            external_call["dispatch_sync_f", NoneType](self.serial, Int(0), Pointer(to=done).unsafe_bitcast[Int]()[])
            external_call["dispatch_release", NoneType](self.serial)
        _ = self.inbox[].fd

    def next(mut self, mut name: String, mut again: Bool) raises -> Optional[String]:
        if self.position == len(self.batch):
            self.batch = []
            self.position = 0
            self.inbox[].lock.enter()
            var lost = self.inbox[].overflow
            swap(self.batch, self.inbox[].items)
            self.inbox[].lock.leave()
            if lost:
                raise Error("ERR_FS_WATCHER_QUEUE_OVERFLOW: File watch queue overflow")
        var prefix = self.root + "/" if self.root != "/" else String("/")
        while self.position < len(self.batch):
            ref item = self.batch[self.position]
            self.position += 1
            if item.path == self.root:
                name = ""
            elif item.path.startswith(prefix):
                var part = String(item.path[byte = prefix.byte_length():])
                if not self.recursive and "/" in part:
                    continue
                name = part^
            else:
                continue
            if item.flags & _RENAME:
                again = Bool(item.flags & _CHANGE)
                return String("rename")
            if item.flags & _CHANGE:
                return String("change")
        return None


struct State(Watching):
    var fd: Int32
    var file: Int32
    var folder: Optional[_Folder]
    var basename: String
    var name: String
    var again: Bool

    def __init__(out self, fd: Int32, basename: String):
        self.fd = fd
        self.file = -1
        self.folder = None
        self.basename = basename
        self.name = ""
        self.again = False

    def __deinit__(deinit self):
        self.close()

    def close(mut self):
        self.folder = None
        if self.file >= 0:
            close_descriptor(self.file)
            self.file = -1
        if self.fd >= 0:
            close_descriptor(self.fd)
            self.fd = -1

    def poll(mut self) raises -> Optional[String]:
        var timeout = Array[Int, 2](fill=0)
        while self.fd >= 0:
            if self.again:
                self.again = False
                self.name = self.basename
                return String("change")
            if self.folder:
                var kind = self.folder.value().next(self.name, self.again)
                if kind:
                    if self.again:
                        self.basename = self.name
                    return kind^
            var event = Event(0, 0, 0)
            var count = events(self.fd, Pointer(to=event), 1, Int(timeout.unsafe_ptr()))
            if not count:
                return None
            if count < 0:
                var code = errno()
                if code != EINTR:
                    raise failure("kevent", code)
                continue
            if event.flags & 0x4000:
                raise failure("kevent", Int32(event.data))
            if self.file >= 0:
                self.name = self.basename
                if event.fflags & 0x61:
                    return String("rename")
                return String("change")
        return None

    def descriptor(self) -> Int32:
        return self.fd

    def takeName(mut self) -> String:
        var name = String()
        swap(name, self.name)
        return name^

    @staticmethod
    def start(path: String, basename: String, recursive: Bool) raises -> Self:
        var fd = queue()
        if fd < 0:
            var code = errno()
            raise path_failure("watch", path, code)
        var state = State(fd, basename)
        if is_folder(path):
            var code = change(fd, Event(0, user, add | clear))
            if code:
                raise path_failure("watch", path, code)
            var folder = _Folder(fd, fullPath(path), recursive)
            folder.begin()
            state.folder = folder^
        else:
            state.file = open_path(path, Int32(0x8000))
            var code = change(fd, Event(Int(state.file), _FILE, add | clear, 0x7f))
            if code:
                raise path_failure("watch", path, code)
        return state^


def start(path: String, basename: String, recursive: Bool) raises -> State:
    return State.start(path, basename, recursive)
