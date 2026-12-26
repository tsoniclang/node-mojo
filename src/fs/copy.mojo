from std.ffi import external_call
from std.os.path import normpath
from .file import copy_whole, is_folder_mode
from ..system.descriptor import StatBuffer, mode_of
from .tree import create_with_parents, names_in, parent_of
from ..system.errors import errno, path_failure, terminated
from . import AT_FDCWD, changeMode, file_stat, fullPath, makeLink, readLink, removeFile


def _same(a: StatBuffer, b: StatBuffer) -> Bool:
    return a[0] == b[0] and a[1] == b[1]


def _check_parent(source: StatBuffer, parent: String) raises:
    # Follow aliases at the nearest existing directory and inspect its ancestors.
    var path = String(parent) if parent else String(".")
    while not file_stat(path, True, False):
        path = parent_of(path)
        if not path:
            path = "."
    path = fullPath(path)
    while True:
        if _same(source, file_stat(path, True, True).value()):
            raise Error("ERR_FS_CP_EINVAL: Cannot copy a directory into itself")
        if path == "/":
            return
        path = parent_of(path)


def _times(target: String, info: StatBuffer) raises:
    var name = terminated(target)
    var times = Array[UInt64, 4](fill=0)
    for i in range(4):
        times[i] = info[9 + i]
    if external_call["utimensat", Int32](AT_FDCWD, name.unsafe_ptr(), times.unsafe_ptr(), Int32(0)) != 0:
        var code = errno()
        raise path_failure("utimensat", target, code)


struct CopyLinks(Movable):
    var follow: Bool
    var verbatim: Bool

    def __init__(out self, follow: Bool, verbatim: Bool):
        self.follow = follow
        self.verbatim = verbatim


struct CopyPolicy(Movable):
    var recursive: Bool
    var force: Bool
    var error_on_exist: Bool
    var timestamps: Bool
    var links: CopyLinks

    def __init__(out self, recursive: Bool, force: Bool, error_on_exist: Bool, timestamps: Bool, var links: CopyLinks):
        self.recursive = recursive
        self.force = force
        self.error_on_exist = error_on_exist
        self.timestamps = timestamps
        self.links = links^

    def run(self, source: String, target: String, root: Bool = True, sync: Bool = False) raises:
        var item = file_stat(source, self.links.follow, True)
        ref info = item.value()
        var kind = mode_of(info) & 0o170000
        if sync and kind == 0o120000:
            # Node checks a link supplied directly to cpSync before preserving it.
            _ = file_stat(source, True, True)
        var folder = is_folder_mode(mode_of(info))
        var existing = file_stat(target, self.links.follow, False)
        if existing:
            if _same(info, existing.value()):
                raise Error("ERR_FS_CP_EINVAL: Source and destination must be different")
            var target_folder = is_folder_mode(mode_of(existing.value()))
            if folder and not target_folder:
                raise Error("ERR_FS_CP_DIR_TO_NON_DIR: Cannot overwrite a file with a directory")
            if not folder and target_folder:
                raise Error("ERR_FS_CP_NON_DIR_TO_DIR: Cannot overwrite a directory with a file")
            if not folder and not self.force:
                if self.error_on_exist:
                    raise Error("ERR_FS_CP_EEXIST: Destination already exists")
                return
        if folder and not self.recursive:
            raise Error("ERR_FS_EISDIR: Recursive copy required for a directory")
        if root:
            var parent = parent_of(target)
            if folder:
                _check_parent(info, parent)
            if parent and not existing:
                _ = create_with_parents(parent)
        if folder:
            if not existing:
                _ = create_with_parents(target)
            for name in names_in(source):
                self.run(source + "/" + name, target + "/" + name, root=False)
            if not existing:
                changeMode(target, mode_of(info) & 0o7777)
            return
        if kind == 0o010000:
            raise Error("ERR_FS_CP_FIFO_PIPE: Cannot copy a FIFO")
        if kind == 0o140000:
            raise Error("ERR_FS_CP_SOCKET: Cannot copy a socket")
        if existing:
            removeFile(target)
        if kind == 0o120000:
            var link = readLink(source)
            if not self.links.verbatim and not link.startswith("/"):
                var parent = parent_of(source)
                if not parent.startswith("/"):
                    var absolute = fullPath(".") + "/" + parent
                    parent = absolute^
                var resolved = normpath(parent + "/" + link)
                link = resolved^
            makeLink(link, target)
            return
        copy_whole(source, target)
        if self.timestamps:
            _times(target, info)
