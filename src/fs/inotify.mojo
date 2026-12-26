# One nonblocking inotify queue per watch, including all recursive descendants.
from std.ffi import external_call
from std.memory import ArcPointer
from tsonic_runtime.loop import Loop
from tsonic_runtime.task import Pending
from ..system.descriptor import O_CLOEXEC, close_descriptor
from ..system.errors import EAGAIN, EINTR, EINVAL, ENOENT, ENOTDIR, errno, failure, path_failure, terminated
from ..text.cstring import copied
from .tree import is_folder, scan_folder

comptime _CHANGE = UInt32(0x06)  # MODIFY, ATTRIB
comptime _NEW = UInt32(0x180)  # CREATE, MOVED_TO
comptime _GONE = UInt32(0x240)  # DELETE, MOVED_FROM
comptime _SELF = UInt32(0xc00)  # DELETE_SELF, MOVE_SELF
comptime _DIRECTORY = UInt32(0x40000000)
comptime _OVERFLOW = UInt32(0x4000)
comptime _IGNORED = UInt32(0x8000)
comptime _CHILD = UInt32(0x03000000)  # ONLYDIR, DONT_FOLLOW


def _below(prefix: String, name: String) -> String:
    return prefix + "/" + name if prefix else name.copy()


@fieldwise_init
struct _Scan(Movable):
    var prefix: String
    var names: List[String]
    var kinds: List[UInt8]
    var next: Int


struct _State(Movable):
    var fd: Int32
    var root: String
    var recursive: Bool
    var paths: Dict[Int32, String]
    var scans: List[_Scan]
    var words: List[UInt32]
    var used: Int
    var cursor: Int
    var name: String

    def __init__(out self, fd: Int32, root: String, recursive: Bool):
        self.fd = fd
        self.root = root
        self.recursive = recursive
        self.paths = {}
        self.scans = []
        self.words = List[UInt32]()
        self.words.resize(unsafe_uninit_length=4096)
        self.used = 0
        self.cursor = 0
        self.name = ""

    def __deinit__(deinit self):
        if self.fd >= 0:
            close_descriptor(self.fd)

    def add(mut self, path: String, relative: String, child: Bool) raises:
        var flags = _CHANGE | _NEW | _GONE | _SELF
        if child:
            flags |= _CHILD
        var name = terminated(path)
        var wd = external_call["inotify_add_watch", Int32](self.fd, name.unsafe_ptr(), flags)
        if wd < 0:
            var code = errno()
            if child and (code == ENOENT or code == ENOTDIR):
                return
            raise path_failure("watch", path, code)
        # A queued CREATE can name a directory already visited on the walk.
        if wd in self.paths:
            return
        self.paths[wd] = relative
        if self.recursive:
            var kinds = List[UInt8]()
            var names = scan_folder(path, True, kinds)
            self.scans.append(_Scan(relative, names^, kinds^, 0))

    def descend(mut self) raises -> Bool:
        while self.scans:
            ref top = self.scans[len(self.scans) - 1]
            if top.next == len(top.names):
                _ = self.scans.pop()
                continue
            var index = top.next
            top.next += 1
            self.name = _below(top.prefix, top.names[index])
            if top.kinds[index] == 4:
                self.child()
            return True
        return False

    def child(mut self) raises:
        var relative = self.name.copy()
        var path = _below(self.root, relative)
        self.add(path, relative, True)

    def remove(mut self) raises:
        var prefix = self.name + "/"
        var dead = List[Int32]()
        for wd in self.paths:
            ref path = self.paths[wd]
            if path == self.name or path.startswith(prefix):
                dead.append(wd)
        for wd in dead:
            _ = self.paths.pop(wd, "")
            if external_call["inotify_rm_watch", Int32](self.fd, wd) < 0:
                var code = errno()
                if code != EINVAL:  # The kernel already removed a deleted directory.
                    raise failure("inotify_rm_watch", code)

    def fill(mut self) raises -> Bool:
        while True:
            var count = external_call["read", Int](self.fd, self.words.unsafe_ptr(), len(self.words) * 4)
            if count > 0:
                self.cursor = 0
                self.used = count // 4
                return True
            if count == 0:
                raise Error("EIO: Unexpected end of inotify queue")
            var code = errno()
            if code == EAGAIN:
                return False
            if code != EINTR:
                raise failure("read", code)

    def poll(mut self) raises -> Optional[String]:
        if self.descend():
            return String("rename")
        while self.fd >= 0:
            if self.cursor == self.used and not self.fill():
                return None
            # Linux supplies complete records, each with four words and a padded name.
            var at = self.cursor
            var wd = Int32(self.words[at])
            var mask = self.words[at + 1]
            var size = Int(self.words[at + 3])
            self.cursor += 4 + size // 4
            if mask & _OVERFLOW:
                raise Error("ERR_FS_WATCHER_QUEUE_OVERFLOW: File watch queue overflow")
            if mask & _IGNORED:
                _ = self.paths.pop(wd, "")
                continue
            if wd not in self.paths:
                continue
            ref prefix = self.paths[wd]
            if size:
                var item = copied(Int(self.words.unsafe_ptr().unsafe_offset(at + 4)))
                self.name = _below(prefix, item)
            else:
                self.name = prefix
            if self.recursive and mask & _DIRECTORY:
                if mask & _NEW:
                    self.child()
                elif mask & _GONE:
                    self.remove()
            return String("change") if mask & _CHANGE else String("rename")
        return None


@fieldwise_init
struct NativeWatch(ImplicitlyCopyable, Identifiable):
    var state: ArcPointer[_State]

    def __is__(self, other: Self) -> Bool:
        return self.state is other.state


def watchOpen(path: String, basename: String, recursive: Bool) raises -> NativeWatch:
    var folder = is_folder(path)
    var fd = external_call["inotify_init1", Int32](O_CLOEXEC | Int32(2048))
    if fd < 0:
        var code = errno()
        raise path_failure("watch", path, code)
    var state = _State(fd, path, folder and recursive)
    state.add(path, "" if folder else basename, False)
    while state.descend():
        pass
    return NativeWatch(ArcPointer(state^))


def watchNext(source: NativeWatch) raises -> Optional[String]:
    return source.state[].poll()


def watchName(source: NativeWatch) -> String:
    var name = String()
    swap(name, source.state[].name)
    return name^


def watchReady(mut loop: Loop, source: NativeWatch) raises -> Pending[NoneType]:
    return loop.readable(source.state[].fd)


def watchClosed(source: NativeWatch) -> Bool:
    return source.state[].fd < 0


def watchClose(mut loop: Loop, source: NativeWatch):
    var fd = source.state[].fd
    if fd >= 0:
        source.state[].fd = -1
        loop.interrupt(fd)
        close_descriptor(fd)
