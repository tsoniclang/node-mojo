from std.ffi import external_call
from ..system.descriptor import StatBuffer, mode_of
from ..system.errno import ENOTSUP, EOPNOTSUPP
from ..system.errors import errno, path_failure, terminated


def transfer(source: Int32, target: Int32, info: StatBuffer, path: String) raises -> Bool:
    if (mode_of(info) & 0o170000) != 0o100000:
        return False
    # COPYFILE_DATA copies only the data fork. Mode and times belong to the caller.
    if external_call["fcopyfile", Int32](source, target, Int(0), UInt32(8)) == 0:
        return True
    var code = errno()
    if code == ENOTSUP or code == EOPNOTSUPP:
        # Restart at zero only when the host did not support this operation.
        if external_call["lseek", Int](source, Int(0), Int32(0)) < 0:
            var seek = errno()
            raise path_failure("lseek", path, seek)
        if external_call["lseek", Int](target, Int(0), Int32(0)) < 0:
            var seek = errno()
            raise path_failure("lseek", path, seek)
        if external_call["ftruncate", Int32](target, Int(0)) != 0:
            var truncate = errno()
            raise path_failure("ftruncate", path, truncate)
        return False
    raise path_failure("fcopyfile", path, code)


def fileSystemNumbers(path: String) raises -> Array[Int64, 7]:
    var name = terminated(path)
    # Darwin arm64 statfs has 2168 bytes, including both mount paths.
    var info = Array[UInt64, 271](fill=0)
    if external_call["statfs", Int32](name.unsafe_ptr(), info.unsafe_ptr()) != 0:
        var code = errno()
        raise path_failure("statfs", path, code)
    var result = Array[Int64, 7](fill=0)
    result[0] = Int64(info[7] >> 32)
    result[1] = Int64(info[0] & 0xffffffff)
    for index in range(5):
        result[index + 2] = Int64(info[index + 1])
    return result^
