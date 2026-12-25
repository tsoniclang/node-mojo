# The cases of node:fs, through the native functions that fs.ts calls.
from check import check, section
from tsonic_native.node_mojo.fs import (
    copyContents, fullPath, listFolder, makeFolder, makeLink, makeTemporary, pathExists, readBytes, readText,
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
    print(readText(root + "/append.txt"))

    section("fs/bytes")
    var data: List[UInt8] = [0, 1, 2, 255]
    writeBytes(root + "/bytes.bin", Span(data), False)
    var bytes = readBytes(root + "/bytes.bin")
    print(len(bytes))
    for byte in bytes:
        print(byte)

    section("fs/copy-over")
    write(root + "/from.txt", "new")
    write(root + "/to.txt", "old and longer")
    copyContents(root + "/from.txt", root + "/to.txt")
    print(readText(root + "/to.txt"))

    section("fs/empty")
    write(root + "/empty.txt", "")
    print(len(readBytes(root + "/empty.txt")))
    print(statNumbers(root + "/empty.txt", True)[1])

    section("fs/text-utf8")
    write(root + "/text.txt", "café 😀")
    print(readText(root + "/text.txt"))
    print(statNumbers(root + "/text.txt", True)[1])


def errors(root: String) raises:
    section("fs/exists-already")
    _ = makeFolder(root + "/folder", False)
    print("true" if fails(root + "/folder", "EEXIST", "mkdir") else "false")

    section("fs/mkdir-missing-parent")
    print("missing parent", "true" if fails(root + "/x/y", "ENOENT", "mkdir") else "false")

    section("fs/nested-folders")
    _ = makeFolder(root + "/a/b/c", True)
    print("exists", "true" if pathExists(root + "/a/b/c") else "false")

    section("fs/read-missing")
    print("read missing", "true" if fails(root + "/missing.txt", "ENOENT", "read") else "false")


def links(root: String) raises:
    section("fs/rename")
    write(root + "/old.txt", "hello")
    renameEntry(root + "/old.txt", root + "/new.txt")
    print("old", "true" if pathExists(root + "/old.txt") else "false",
          "new", "true" if pathExists(root + "/new.txt") else "false")

    section("fs/symlink-missing")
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
    check("stat-parent", not statOptional(base + "/file/x", True, False))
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
    check("copy-onto-itself", readText(base + "/file") == "content")
    var large = List[UInt8](capacity=300000)
    for index in range(300000):
        large.append(UInt8(index % 251))
    writeBytes(base + "/large", Span(large), False)
    copyContents(base + "/large", base + "/large-copy")
    var copy = readBytes(base + "/large-copy")
    check("copy-large", copy == large)
    check("read-proc", readText("/proc/self/status").startswith("Name:"))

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


def main() raises:
    # A new folder below the working folder, which the runner puts into .temp/. It stays there.
    var root = makeTemporary("node-mojo-")
    root = fullPath(root)
    basics(root)
    errors(root)
    links(root)
    more(root)
