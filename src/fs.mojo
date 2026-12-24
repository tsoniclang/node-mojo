# The functions that fs.ts declares. Files are in fsfile.mojo, folders in fstree.mojo.
from std.ffi import external_call

from .fsfile import StatBuffer, copy_whole, mode_of, read_whole, write_whole
from .fstree import create, create_with_parents, names_in, remove_tree
from .syserror import copied, errno, failure, terminated


def statNumbers(path: String, follow: Bool) raises -> Array[Int64, 4]:
    var name = terminated(path)
    var info = StatBuffer(fill=0)
    var status: Int32
    if follow:
        status = external_call["stat", Int32](name.unsafe_ptr(), info.unsafe_ptr())
    else:
        status = external_call["lstat", Int32](name.unsafe_ptr(), info.unsafe_ptr())
    if status != 0:
        var code = errno()
        var call: StaticString = "stat" if follow else "lstat"
        raise failure(call, path, code)
    var result = Array[Int64, 4](fill=0)
    result[0] = Int64(mode_of(info))
    result[1] = Int64(info[6])
    result[2] = Int64(info[11])
    result[3] = Int64(info[12])
    return result^


def pathExists(path: String) -> Bool:
    try:
        var name = terminated(path)
        return external_call["access", Int32](name.unsafe_ptr(), Int32(0)) == 0
    except:
        # A text with U+0000 names no file.
        return False


def readBytes(path: String) raises -> List[UInt8]:
    return read_whole(path)


def readText(path: String) raises -> String:
    var data = read_whole(path)
    return String(from_utf8_lossy=data)


def writeBytes(path: String, data: Span[UInt8, _], append: Bool) raises:
    write_whole(path, data, append)


def writeText(path: String, data: String, append: Bool) raises:
    write_whole(path, data.as_bytes(), append)


def copyContents(source: String, target: String) raises:
    copy_whole(source, target)


def makeFolder(path: String, parents: Bool) raises:
    if parents:
        create_with_parents(path)
        return
    var code = create(path)
    if code != 0:
        raise failure("mkdir", path, code)


def makeTemporary(prefix: String) raises -> String:
    var name = terminated(prefix + "XXXXXX")
    if external_call["mkdtemp", Int](name.unsafe_ptr()) == 0:
        raise failure("mkdtemp", prefix, errno())
    return String(from_utf8_lossy=Span(name)[0 : len(name) - 1])


def listFolder(path: String) raises -> List[String]:
    return names_in(path)


def fullPath(path: String) raises -> String:
    var name = terminated(path)
    var address = external_call["realpath", Int](name.unsafe_ptr(), Int(0))
    if address == 0:
        raise failure("realpath", path, errno())
    var result = copied(address)
    external_call["free", NoneType](address)
    return result^


def renameEntry(source: String, target: String) raises:
    var old = terminated(source)
    var new = terminated(target)
    if external_call["rename", Int32](old.unsafe_ptr(), new.unsafe_ptr()) != 0:
        raise failure("rename", source, target, errno())


def makeLink(target: String, path: String) raises:
    var content = terminated(target)
    var name = terminated(path)
    if external_call["symlink", Int32](content.unsafe_ptr(), name.unsafe_ptr()) != 0:
        raise failure("symlink", target, path, errno())


def removeFile(path: String) raises:
    var name = terminated(path)
    if external_call["unlink", Int32](name.unsafe_ptr()) != 0:
        raise failure("unlink", path, errno())


def removeEntry(path: String, force: Bool, recursive: Bool) raises:
    remove_tree(path, force, recursive)
