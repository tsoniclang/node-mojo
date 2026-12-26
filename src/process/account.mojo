# Linux x86-64 and Darwin arm64 passwd and group records. The account name is first and the numeric id starts at byte 16.
from std.ffi import external_call
from std.sys.info import CompilationTarget
from ..system.errno import ERANGE, ENOENT
from ..system.errors import errno, failure, terminated
from ..text.cstring import copied


comptime _RECORD_WORDS = 6 if CompilationTarget.is_linux() else 9


def _lookup(by_name: Bool, user: Bool, name: String, number: UInt32) raises -> Tuple[UInt32, String]:
    var raw = terminated(name)
    var record = Array[UInt64, _RECORD_WORDS](fill=0)
    var found = Int(0)
    var buffer = List[UInt8]()
    var capacity = 1024
    while True:
        buffer.resize(unsafe_uninit_length=capacity)
        var code: Int32
        if not by_name:
            code = external_call["getpwuid_r", Int32](
                number, record.unsafe_ptr(), buffer.unsafe_ptr(), capacity, Pointer(to=found)
            )
        elif user:
            code = external_call["getpwnam_r", Int32](
                raw.unsafe_ptr(), record.unsafe_ptr(), buffer.unsafe_ptr(), capacity, Pointer(to=found)
            )
        else:
            code = external_call["getgrnam_r", Int32](
                raw.unsafe_ptr(), record.unsafe_ptr(), buffer.unsafe_ptr(), capacity, Pointer(to=found)
            )
        if code == ERANGE:
            capacity *= 2
            continue
        if code and code != ENOENT:
            raise failure("credential lookup", code)
        if code == ENOENT or not found:
            raise Error("ERR_UNKNOWN_CREDENTIAL: No such user or group")
        # Keep the caller's storage live until the end of the copy.
        var label = String() if by_name else copied(Int(record[0]))
        _ = buffer.unsafe_ptr()
        return (UInt32(record[2] & 0xFFFFFFFF), label^)


def account_id(name: String, user: Bool) raises -> UInt32:
    return _lookup(True, user, name, 0)[0]


def username(number: UInt32) raises -> String:
    return _lookup(False, True, "", number)[1]


def change_id(user: Bool, effective: Bool, number: UInt32) raises:
    var status: Int32
    if user:
        status = external_call["seteuid", Int32](number) if effective else external_call["setuid", Int32](number)
    else:
        status = external_call["setegid", Int32](number) if effective else external_call["setgid", Int32](number)
    if status:
        var code = errno()
        if user:
            if effective:
                raise failure("seteuid", code)
            raise failure("setuid", code)
        if effective:
            raise failure("setegid", code)
        raise failure("setgid", code)


def change_groups(groups: List[UInt32]) raises:
    if external_call["setgroups", Int32](len(groups), groups.unsafe_ptr()) != 0:
        var code = errno()
        raise failure("setgroups", code)


def initialize_groups(user: String, group: UInt32) raises:
    var name = terminated(user)
    if external_call["initgroups", Int32](name.unsafe_ptr(), group) != 0:
        var code = errno()
        raise failure("initgroups", code)
