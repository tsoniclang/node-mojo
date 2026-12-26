from std.ffi import external_call
from std.sys.info import CompilationTarget

comptime _KIND = 18 if CompilationTarget.is_linux() else 20
comptime _NAME = _KIND + 1


def whole() raises -> Int:
    with open("data", "r") as source:
        var values = source.read_bytes()
        with open("written", "w") as target:
            target.write_bytes(Span(values))
        return len(values)


def chunks(source: Int, target: Int) raises -> Int:
    var data = List[UInt8](length=65536, fill=0)
    var total = 0
    while True:
        var size = external_call["fread", Int](data.unsafe_ptr(), Int(1), len(data), source)
        if not size:
            if external_call["ferror", Int32](source):
                raise Error("read")
            break
        var written = external_call["fwrite", Int](data.unsafe_ptr(), Int(1), size, target)
        if written != size:
            raise Error("write")
        total += size
    return total


def stream() raises -> Int:
    var source = external_call["fopen", Int]("data\0".as_bytes().unsafe_ptr(), "rb\0".as_bytes().unsafe_ptr())
    if not source:
        raise Error("input")
    var target = external_call["fopen", Int]("written\0".as_bytes().unsafe_ptr(), "wb\0".as_bytes().unsafe_ptr())
    if not target:
        _ = external_call["fclose", Int32](source)
        raise Error("output")
    try:
        return chunks(source, target)
    finally:
        var first = external_call["fclose", Int32](source)
        var last = external_call["fclose", Int32](target)
        if first != 0 or last != 0:
            raise Error("close")


def copied(address: Int) raises -> String:
    var ptr = Pointer[UInt8, ImmUnsafeAnyOrigin](unsafe_from_address=address)
    var size = external_call["strlen", Int](ptr)
    return String(from_utf8=Span[UInt8, ImmUnsafeAnyOrigin](unsafe_ptr=ptr, length=size))


def walk(path: String, prefix: String, mut result: List[String]) raises:
    from std.os.path import isdir
    var folder = path + "\0"
    var stream = external_call["opendir", Int](folder.as_bytes().unsafe_ptr())
    if not stream:
        raise Error("opendir")
    try:
        while True:
            var entry = external_call["readdir", Int](stream)
            if not entry:
                break
            var name = copied(entry + _NAME)
            if name == "." or name == "..":
                continue
            var kind = Pointer[UInt8, ImmUnsafeAnyOrigin](unsafe_from_address=entry + _KIND)[]
            var relative = prefix + name
            if kind == 4 or (kind == 0 and isdir(path + "/" + name)):
                walk(path + "/" + name, relative + "/", result)
            result.append(relative^)
    finally:
        _ = external_call["closedir", Int32](stream)


def run(name: String) raises -> Int:
    var total = 0
    if name == "whole":
        for _ in range(64):
            total += whole()
    elif name == "stream":
        for _ in range(32):
            total += stream()
    elif name == "walk":
        for _ in range(128):
            var names = List[String]()
            walk("tree", "", names)
            if len(names) != 264:
                raise Error("entry count")
            for path in names:
                total += len(path.as_bytes())
    else:
        raise Error("unknown file case")
    return total
