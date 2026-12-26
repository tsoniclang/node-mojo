from std.ffi import external_call
from ..system.errno import EINTR, EINVAL, ENOSYS, EOPNOTSUPP, EXDEV
from ..system.errors import errno, path_failure, terminated


def transfer(source: Int32, target: Int32, path: String) raises:
    while True:
        var moved = external_call["copy_file_range", Int](source, Int(0), target, Int(0), Int(1) << 30, UInt32(0))
        if moved > 0:
            continue
        if moved < 0:
            var code = errno()
            if code == EINTR:
                continue
            if code != EXDEV and code != EINVAL and code != ENOSYS and code != EOPNOTSUPP:
                raise path_failure("copy_file_range", path, code)
        return


def fileSystemNumbers(path: String) raises -> Array[Int64, 7]:
    var name = terminated(path)
    var info = Array[UInt64, 15](fill=0)
    if external_call["statfs", Int32](name.unsafe_ptr(), info.unsafe_ptr()) != 0:
        var code = errno()
        raise path_failure("statfs", path, code)
    var result = Array[Int64, 7](fill=0)
    for index in range(7):
        result[index] = Int64(info[index])
    return result^
