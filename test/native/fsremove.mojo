# The cases of rmSync. Removal is confined to the temporary tree made below.
from check import check, section
from tsonic_native.node_mojo.fs import makeFolder, makeLink, makeTemporary, pathExists, removeEntry, writeText


def fails(path: String, code: String) -> Bool:
    try:
        removeEntry(path, False, False)
        return False
    except error:
        return String(error).startswith(code + ": ")


def main() raises:
    var root = makeTemporary("node-mojo-")

    section("fs/errors/not-empty")
    _ = makeFolder(root + "/full", False)
    writeText(root + "/full/file.txt", "x", False)
    try:
        removeEntry(root + "/full", False, False)
        print("not thrown")
    except:
        print("true")

    section("fs/errors/rm-missing")
    print("without force", "true" if fails(root + "/missing", "ENOENT") else "false")
    removeEntry(root + "/missing", True, False)
    print("with force ok")

    section("own")
    check("rm-folder-without-recursive", fails(root + "/full", "EISDIR"))
    # A tree with a link to a folder outside of it: the link goes, the folder stays.
    _ = makeFolder(root + "/keep", False)
    writeText(root + "/keep/inside", "x", False)
    _ = makeFolder(root + "/tree/deep/deeper", True)
    writeText(root + "/tree/deep/deeper/leaf", "x", False)
    makeLink("../keep", root + "/tree/to-keep")
    makeLink("../nowhere", root + "/tree/broken")
    removeEntry(root + "/tree", False, True)
    check("rm-tree", not pathExists(root + "/tree"))
    check("rm-kept-target", pathExists(root + "/keep/inside"))
