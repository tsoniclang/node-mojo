# The error of a system call.
from std.builtin.globals import global_constant
from std.ffi import ErrNo, external_call, get_errno, set_errno
from std.sys.info import CompilationTarget
from ..text.cstring import copied


# In the order exposed by node:os.constants.errno. The first name wins for an alias.
comptime _linux = CompilationTarget.is_linux()
comptime _Row = Tuple[StaticString, Int32]
comptime _rows: Array[_Row, 79] = [
    (StaticString("E2BIG"), Int32(7)),
    (StaticString("EACCES"), Int32(13)),
    (StaticString("EADDRINUSE"), Int32(98 if _linux else 48)),
    (StaticString("EADDRNOTAVAIL"), Int32(99 if _linux else 49)),
    (StaticString("EAFNOSUPPORT"), Int32(97 if _linux else 47)),
    (StaticString("EAGAIN"), Int32(11 if _linux else 35)),
    (StaticString("EALREADY"), Int32(114 if _linux else 37)),
    (StaticString("EBADF"), Int32(9)),
    (StaticString("EBADMSG"), Int32(74 if _linux else 94)),
    (StaticString("EBUSY"), Int32(16)),
    (StaticString("ECANCELED"), Int32(125 if _linux else 89)),
    (StaticString("ECHILD"), Int32(10)),
    (StaticString("ECONNABORTED"), Int32(103 if _linux else 53)),
    (StaticString("ECONNREFUSED"), Int32(111 if _linux else 61)),
    (StaticString("ECONNRESET"), Int32(104 if _linux else 54)),
    (StaticString("EDEADLK"), Int32(35 if _linux else 11)),
    (StaticString("EDESTADDRREQ"), Int32(89 if _linux else 39)),
    (StaticString("EDOM"), Int32(33)),
    (StaticString("EDQUOT"), Int32(122 if _linux else 69)),
    (StaticString("EEXIST"), Int32(17)),
    (StaticString("EFAULT"), Int32(14)),
    (StaticString("EFBIG"), Int32(27)),
    (StaticString("EHOSTUNREACH"), Int32(113 if _linux else 65)),
    (StaticString("EIDRM"), Int32(43 if _linux else 90)),
    (StaticString("EILSEQ"), Int32(84 if _linux else 92)),
    (StaticString("EINPROGRESS"), Int32(115 if _linux else 36)),
    (StaticString("EINTR"), Int32(4)),
    (StaticString("EINVAL"), Int32(22)),
    (StaticString("EIO"), Int32(5)),
    (StaticString("EISCONN"), Int32(106 if _linux else 56)),
    (StaticString("EISDIR"), Int32(21)),
    (StaticString("ELOOP"), Int32(40 if _linux else 62)),
    (StaticString("EMFILE"), Int32(24)),
    (StaticString("EMLINK"), Int32(31)),
    (StaticString("EMSGSIZE"), Int32(90 if _linux else 40)),
    (StaticString("EMULTIHOP"), Int32(72 if _linux else 95)),
    (StaticString("ENAMETOOLONG"), Int32(36 if _linux else 63)),
    (StaticString("ENETDOWN"), Int32(100 if _linux else 50)),
    (StaticString("ENETRESET"), Int32(102 if _linux else 52)),
    (StaticString("ENETUNREACH"), Int32(101 if _linux else 51)),
    (StaticString("ENFILE"), Int32(23)),
    (StaticString("ENOBUFS"), Int32(105 if _linux else 55)),
    (StaticString("ENODATA"), Int32(61 if _linux else 96)),
    (StaticString("ENODEV"), Int32(19)),
    (StaticString("ENOENT"), Int32(2)),
    (StaticString("ENOEXEC"), Int32(8)),
    (StaticString("ENOLCK"), Int32(37 if _linux else 77)),
    (StaticString("ENOLINK"), Int32(67 if _linux else 97)),
    (StaticString("ENOMEM"), Int32(12)),
    (StaticString("ENOMSG"), Int32(42 if _linux else 91)),
    (StaticString("ENOPROTOOPT"), Int32(92 if _linux else 42)),
    (StaticString("ENOSPC"), Int32(28)),
    (StaticString("ENOSR"), Int32(63 if _linux else 98)),
    (StaticString("ENOSTR"), Int32(60 if _linux else 99)),
    (StaticString("ENOSYS"), Int32(38 if _linux else 78)),
    (StaticString("ENOTCONN"), Int32(107 if _linux else 57)),
    (StaticString("ENOTDIR"), Int32(20)),
    (StaticString("ENOTEMPTY"), Int32(39 if _linux else 66)),
    (StaticString("ENOTSOCK"), Int32(88 if _linux else 38)),
    (StaticString("ENOTSUP"), Int32(95 if _linux else 45)),
    (StaticString("ENOTTY"), Int32(25)),
    (StaticString("ENXIO"), Int32(6)),
    (StaticString("EOPNOTSUPP"), Int32(95 if _linux else 102)),
    (StaticString("EOVERFLOW"), Int32(75 if _linux else 84)),
    (StaticString("EPERM"), Int32(1)),
    (StaticString("EPIPE"), Int32(32)),
    (StaticString("EPROTO"), Int32(71 if _linux else 100)),
    (StaticString("EPROTONOSUPPORT"), Int32(93 if _linux else 43)),
    (StaticString("EPROTOTYPE"), Int32(91 if _linux else 41)),
    (StaticString("ERANGE"), Int32(34)),
    (StaticString("EROFS"), Int32(30)),
    (StaticString("ESPIPE"), Int32(29)),
    (StaticString("ESRCH"), Int32(3)),
    (StaticString("ESTALE"), Int32(116 if _linux else 70)),
    (StaticString("ETIME"), Int32(62 if _linux else 101)),
    (StaticString("ETIMEDOUT"), Int32(110 if _linux else 60)),
    (StaticString("ETXTBSY"), Int32(26)),
    (StaticString("EWOULDBLOCK"), Int32(11 if _linux else 35)),
    (StaticString("EXDEV"), Int32(18)),
]


def errno_count() -> Int:
    comptime count = len(_rows)
    return count


def errno_row(index: Int) -> _Row:
    return global_constant[_rows]()[index].copy()


def _number(name: StaticString) -> Int32:
    comptime for i in range(len(_rows)):
        comptime key = _rows[i][0]
        comptime value = _rows[i][1]
        if key == name:
            return value
    return -1


comptime EAFNOSUPPORT = _number("EAFNOSUPPORT")
comptime EAGAIN = _number("EAGAIN")
comptime ECONNABORTED = _number("ECONNABORTED")
comptime ECONNRESET = _number("ECONNRESET")
comptime EEXIST = _number("EEXIST")
comptime EINPROGRESS = _number("EINPROGRESS")
comptime EINTR = _number("EINTR")
comptime EINVAL = _number("EINVAL")
comptime EIO = _number("EIO")
comptime EISDIR = _number("EISDIR")
comptime ELOOP = _number("ELOOP")
comptime ENOENT = _number("ENOENT")
comptime ENOSYS = _number("ENOSYS")
comptime ENOTCONN = _number("ENOTCONN")
comptime ENOTDIR = _number("ENOTDIR")
comptime ENOTSUP = _number("ENOTSUP")
comptime EOPNOTSUPP = _number("EOPNOTSUPP")
comptime EPIPE = _number("EPIPE")
comptime EPROTO = _number("EPROTO")
comptime ERANGE = _number("ERANGE")
comptime EWOULDBLOCK = _number("EWOULDBLOCK")
comptime EXDEV = _number("EXDEV")


def code_name(code: Int32) -> String:
    ref rows = global_constant[_rows]()
    for i in range(len(rows)):
        if rows[i][1] == code:
            return String(rows[i][0])
    comptime if _linux:
        var name = external_call["strerrorname_np", Int](code)
        if name:
            return copied(name)
    return String("E", code)


def errno() -> Int32:
    return Int32(get_errno().value)


def clear_errno():
    set_errno(ErrNo(0))


def describe(code: Int32) -> String:
    """`ENOENT: No such file or directory`."""
    var known = code_name(code)
    var text = external_call["strerror", Pointer[UInt8, ImmUnsafeAnyOrigin]](code)
    return known + ": " + copied(Int(text))


def failure(call: StaticString, code: Int32) -> Error:
    return Error(describe(code) + ", " + call)
