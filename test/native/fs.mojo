# The cases of node:fs, through the native functions that fs.ts calls.
from tsonic_native.node_mojo.fs.copy import CopyLinks, CopyPolicy
from check import check, section
from tsonic_runtime.loop import Loop
from tsonic_native.node_mojo.fs.inotify import (
    NativeWatch, watchOpen, watchClosed, watchNext, watchName, watchClose, watchReady,
)
from tsonic_native.node_mojo.fs import (
    copyContents, cpNative, fullPath, listFolder, makeFolder, makeLink, makeTemporary, pathExists, readBytes, readLink, readText,
    removeFile, renameEntry, statNumbers, statOptional, writeBytes, writeText,
)


def kind(found: Array[Int64, 4]) -> Int64:
    return found[0] & 61440


def write(path: String, text: String) raises:
    writeText(path, text, False)


def fails(path: String, code: String, action: String) -> Bool:
    """The action fails with an error whose text begins with the code."""
    try:
        if action == "read":
            _ = readBytes(path)
        elif action == "stat":
            _ = statNumbers(path, True)
        elif action == "stat-optional":
            _ = statOptional(path, True, False)
        elif action == "lstat-optional":
            _ = statOptional(path, False, False)
        elif action == "mkdir":
            _ = makeFolder(path, False)
        elif action == "mkdirs":
            _ = makeFolder(path, True)
        elif action == "unlink":
            removeFile(path)
        elif action == "list":
            _ = listFolder(path)
        elif action == "full":
            _ = fullPath(path)
        return False
    except error:
        var text = String(error)
        if not text.startswith(code + ": "):
            print("  got", text)
            return False
        return True


def basics(root: String) raises:
    section("fs/append")
    write(root + "/append.txt", "first")
    writeText(root + "/append.txt", "second", True)
    print(readText(root + "/append.txt", "utf8"))

    section("fs/bytes")
    var data: List[UInt8] = [0, 1, 2, 255]
    writeBytes(root + "/bytes.bin", Span(data), False)
    var bytes = readBytes(root + "/bytes.bin")
    print(len(bytes))
    for byte in bytes:
        print(byte)

    section("fs/errors/copy-over")
    write(root + "/from.txt", "new")
    write(root + "/to.txt", "old and longer")
    copyContents(root + "/from.txt", root + "/to.txt")
    print(readText(root + "/to.txt", "utf8"))

    section("fs/empty")
    write(root + "/empty.txt", "")
    print(len(readBytes(root + "/empty.txt")))
    print(statNumbers(root + "/empty.txt", True)[1])

    section("fs/text-utf8")
    write(root + "/text.txt", "café 😀")
    print(readText(root + "/text.txt", "utf8"))
    print(statNumbers(root + "/text.txt", True)[1])


def errors(root: String) raises:
    section("fs/errors/exists-already")
    _ = makeFolder(root + "/folder", False)
    print("true" if fails(root + "/folder", "EEXIST", "mkdir") else "false")

    section("fs/errors/mkdir-missing-parent")
    print("missing parent", "true" if fails(root + "/x/y", "ENOENT", "mkdir") else "false")

    section("fs/nested-folders")
    _ = makeFolder(root + "/a/b/c", True)
    print("exists", "true" if pathExists(root + "/a/b/c") else "false")

    section("fs/errors/read-missing")
    print("read missing", "true" if fails(root + "/missing.txt", "ENOENT", "read") else "false")


def links(root: String) raises:
    section("fs/rename")
    write(root + "/old.txt", "hello")
    renameEntry(root + "/old.txt", root + "/new.txt")
    print("old", "true" if pathExists(root + "/old.txt") else "false",
          "new", "true" if pathExists(root + "/new.txt") else "false")

    section("fs/errors/symlink-missing")
    makeLink(root + "/nothing.txt", root + "/dangling")
    var exists = "true" if pathExists(root + "/dangling") else "false"
    print("exists", exists, "link", "true" if kind(statNumbers(root + "/dangling", False)) == 40960 else "false")
    print("stat missing", "true" if fails(root + "/dangling", "ENOENT", "stat") else "false")

    section("fs/symlink-stat")
    write(root + "/target.txt", "x")
    makeLink(root + "/target.txt", root + "/link.txt")
    var own = statNumbers(root + "/link.txt", False)
    var followed = statNumbers(root + "/link.txt", True)
    print("lstat", "true" if kind(own) == 40960 else "false", "stat", "true" if kind(followed) == 40960 else "false",
          "file", "true" if kind(followed) == 32768 else "false")


def more(root: String) raises:
    section("own")
    var base = root + "/own"
    _ = makeFolder(base, False)
    check("mkdir-recursive-existing", not fails(base, "EEXIST", "mkdirs"))
    write(base + "/file", "content")
    check("stat-missing", not statOptional(base + "/missing", True, False))
    check("lstat-missing", not statOptional(base + "/missing", False, False))
    check("stat-parent", fails(base + "/file/x", "ENOTDIR", "stat-optional"))
    check("lstat-parent", fails(base + "/file/x", "ENOTDIR", "lstat-optional"))
    check("stat-required", fails(base + "/file/x", "ENOTDIR", "stat"))
    check("mkdirs-over-file", fails(base + "/file", "EEXIST", "mkdirs"))
    check("mkdirs-below-file", fails(base + "/file/x/y", "ENOTDIR", "mkdirs"))
    check("read-folder", fails(base, "EISDIR", "read"))
    check("unlink-missing", fails(base + "/none", "ENOENT", "unlink"))
    check("list-file", fails(base + "/file", "ENOTDIR", "list"))
    check("nul", not pathExists(base + "/a\0b"))
    check("nul-read", fails(base + "/a\0b", "ERR_INVALID_ARG_VALUE", "read"))

    # Copy onto itself keeps the contents; the mode of the source goes to the target.
    copyContents(base + "/file", base + "/file")
    check("copy-onto-itself", readText(base + "/file", "utf8") == "content")
    var large = List[UInt8](capacity=300000)
    for index in range(300000):
        large.append(UInt8(index % 251))
    writeBytes(base + "/large", Span(large), False)
    copyContents(base + "/large", base + "/large-copy")
    var copy = readBytes(base + "/large-copy")
    check("copy-large", copy == large)
    check("read-proc", readText("/proc/self/status", "utf8").startswith("Name:"))

    _ = makeFolder(base + "/keep", False)
    check("list", len(listFolder(base)) == 4)
    check("realpath", fullPath(base + "/keep/../file") == fullPath(base) + "/file")
    check("utf8-names", len(names_after_writing(base + "/names")) == 1)


def names_after_writing(folder: String) raises -> List[String]:
    _ = makeFolder(folder, False)
    write(folder + "/é 😀", "x")
    var found = listFolder(folder)
    check("name-kept", found[0] == "é 😀")
    return found^


def rejects_copy(source: String, target: String, code: String, recursive: Bool = True) -> Bool:
    try:
        cpNative(source, target, CopyPolicy(recursive, True, False, False, CopyLinks(False, False)))
    except error:
        return String(error).startswith(code + ":")
    return False


def trees(root: String) raises:
    var tree = root + "/tree"
    var file = tree + "/name"
    var alias = root + "/alias"
    _ = makeFolder(tree, False)
    write(file, "contents")
    makeLink(tree, alias)
    makeLink("name", tree + "/link")
    makeLink("missing", tree + "/dangling")

    check("copy-identical", rejects_copy(file, file, "ERR_FS_CP_EINVAL"))
    check("copy-below", rejects_copy(tree, tree + "/some/folder", "ERR_FS_CP_EINVAL"))
    check("copy-through-alias", rejects_copy(tree, alias + "/some/folder", "ERR_FS_CP_EINVAL"))
    check("copy-guard", not pathExists(tree + "/some"))
    check("copy-file-over-dir", rejects_copy(file, tree, "ERR_FS_CP_NON_DIR_TO_DIR"))
    check("copy-dir-over-file", rejects_copy(tree, file, "ERR_FS_CP_DIR_TO_NON_DIR"))
    check("copy-nonrecursive", rejects_copy(tree, root + "/other", "ERR_FS_EISDIR", False))
    cpNative(tree + "/dangling", root + "/other", CopyPolicy(False, True, False, False, CopyLinks(False, False)))
    check("copy-dangling-root", readLink(root + "/other") == tree + "/missing")
    cpNative(tree, root + "/tree-copy", CopyPolicy(True, True, False, False, CopyLinks(False, False)))
    check("copy-link", readLink(root + "/tree-copy/link") == file)
    check("copy-dangling", readLink(root + "/tree-copy/dangling") == tree + "/missing")
    cpNative(tree + "/link", root + "/resolved", CopyPolicy(False, True, False, False, CopyLinks(True, False)))
    check("copy-dereference", readText(root + "/resolved", "utf8") == "contents")
    write(file, "new")
    cpNative(file, root + "/resolved", CopyPolicy(False, False, False, False, CopyLinks(False, False)))
    check("copy-preserve", readText(root + "/resolved", "utf8") == "contents")


def check_overflow(watch: NativeWatch):
    # The kernel reports IN_Q_OVERFLOW with wd=-1 and no cookie or filename.
    ref state = watch.state[]
    state.cursor = 0
    state.used = 4
    state.words[0] = 0xffffffff
    state.words[1] = 0x4000
    state.words[2] = 0
    state.words[3] = 0
    try:
        _ = watchNext(watch)
        check("expected overflow", False)
    except error:
        check("watch overflow", String(error).startswith("ERR_FS_WATCHER_QUEUE_OVERFLOW:"))


def check_tree(mut loop: Loop, root: String) raises:
    var folder = root + "/watch"
    _ = makeFolder(folder + "/inner", True)
    var other = root + "/outside"
    _ = makeFolder(other + "/child", True)
    write(other + "/child/file", "payload")
    makeLink(other, folder + "/link")
    var source = watchOpen(folder, "watch", True)
    check("no descent through links", len(source.state[].paths) == 2)
    check("quiet initial walk", not watchNext(source))
    renameEntry(other, folder + "/in")
    var discoveries: List[String] = ["in", "in/child", "in/child/file"]
    for part in discoveries:
        var kind = watchNext(source)
        check("new tree", kind and kind.value() == "rename" and watchName(source) == part)
    check("new descendants watched", len(source.state[].paths) == 4)
    renameEntry(folder + "/in", other)
    check("move out", watchNext(source) and watchName(source) == "in")
    check("removed subtrees", len(source.state[].paths) == 2)
    check("detached", not watchNext(source))
    check_overflow(source)
    var pending = watchReady(loop, source)
    watchClose(loop, source)
    watchClose(loop, source)
    check("watch close", watchClosed(source))
    pending^.close(loop)


def check_partial(root: String) raises:
    var before = len(listFolder("/proc/self/fd"))
    try:
        var source = watchOpen(root + "/watch", "watch", True)
        source.state[].add(root + "/absent", "absent", False)
        check("expected missing", False)
    except error:
        check("registration failed", String(error).startswith("ENOENT:"))
    check("partial registration released", len(listFolder("/proc/self/fd")) == before)


def main() raises:
    # A new folder below the working folder, which the runner puts into .temp/. It stays there.
    var root = makeTemporary("node-mojo-")
    root = fullPath(root)
    basics(root)
    errors(root)
    links(root)
    more(root)
    trees(root)
    section("own")
    var loop = Loop()
    try:
        check_tree(loop, root)
        check_partial(root)
    finally:
        try:
            loop^.end()
        except problem:
            print("FAIL", problem.text)
