# The functions that os.ts declares.
from std.ffi import external_call
from std.os import getuid
from std.pwd import getpwuid

from std.sys.info import CompilationTarget
from .system import os_linux, os_darwin
from .text.cstring import c_string, copied
from .system.errors import clear_errno, errno, failure

comptime _LINUX = CompilationTarget.is_linux()
comptime _WIDTH = 65 if _LINUX else 256
comptime _UTS_SIZE = 390 if _LINUX else 1280
comptime AF_INET = UInt16(2)
comptime AF_INET6 = UInt16(10) if _LINUX else UInt16(30)
comptime AF_PACKET = UInt16(17) if _LINUX else UInt16(18)
comptime IFF_LIVE = UInt32(0x1 | 0x40)  # IFF_UP and IFF_RUNNING
comptime IFF_LOOPBACK = UInt32(8)


@fieldwise_init
struct AddressSlot(TrivialRegisterPassable):
    var value: Int


def byte_at(address: Int) -> UInt8: return Pointer[UInt8, ImmUnsafeAnyOrigin](unsafe_from_address=address)[]


def word_at(address: Int, offset: Int) -> Int: return Pointer[Int, ImmUnsafeAnyOrigin](unsafe_from_address=address + offset)[]


def dword_at(address: Int, offset: Int) -> UInt32: return Pointer[UInt32, ImmUnsafeAnyOrigin](unsafe_from_address=address + offset)[]


def same_c_text(left: Int, right: Int) -> Bool:
    var a = Pointer[UInt8, ImmUnsafeAnyOrigin](unsafe_from_address=left)
    var b = Pointer[UInt8, ImmUnsafeAnyOrigin](unsafe_from_address=right)
    return external_call["strcmp", Int32](a, b) == 0


def address_family(block: Int) -> UInt16:
    comptime if _LINUX:
        return Pointer[UInt16, ImmUnsafeAnyOrigin](unsafe_from_address=block)[]
    else:
        return UInt16(byte_at(block + 1))


def mac_text(block: Int) -> String:
    var length: Int
    var start: Int
    comptime if _LINUX:
        length = Int(byte_at(block + 11))
        start = block + 12
    else:
        length = Int(byte_at(block + 6))
        start = block + 8 + Int(byte_at(block + 5))
        if start + length > block + Int(byte_at(block)):
            length = 0
    var text = String(unsafe_uninit_length=17)
    var out = text.unsafe_ptr_mut()
    var digits = "0123456789abcdef".as_bytes()
    for i in range(6):
        var value = Int(byte_at(start + i)) if i < length else 0
        if i > 0:
            out.unsafe_offset(3 * i - 1)[] = UInt8(58)
        out.unsafe_offset(3 * i)[] = digits[value >> 4]
        out.unsafe_offset(3 * i + 1)[] = digits[value & 15]
    return text^


def address_text(block: Int, family: UInt16) raises -> String:
    var text = Array[UInt8, 46](fill=0)
    var zero = Array[UInt8, 16](fill=0)
    var af = Int32(family)
    var output: Int
    if block != 0:
        var offset = Int(4) if family == AF_INET else Int(8)
        comptime if _LINUX:
            var source = Pointer[UInt8, ImmUnsafeAnyOrigin](unsafe_from_address=block + offset)
            output = external_call["inet_ntop", Int](af, source, text.unsafe_ptr(), UInt32(46))
        else:
            # A BSD network mask can omit trailing zero bytes.
            var width = 4 if family == AF_INET else 16
            var available = max(0, Int(byte_at(block)) - offset)
            for i in range(min(available, width)):
                zero[i] = byte_at(block + offset + i)
            output = external_call["inet_ntop", Int](af, zero.unsafe_ptr(), text.unsafe_ptr(), UInt32(46))
    else:
        output = external_call["inet_ntop", Int](af, zero.unsafe_ptr(), text.unsafe_ptr(), UInt32(46))
    if output == 0:
        var code = errno()
        raise failure("inet_ntop", code)
    return c_string(Span(text))


def targetArchitecture() -> String: return String("x64") if _LINUX else String("arm64")


def processors() -> UInt32:
    comptime if _LINUX:
        return os_linux.processors()
    else:
        return os_darwin.processors()


def freeMemory() raises -> Int64:
    comptime if _LINUX:
        return os_linux.freeMemory()
    else:
        return os_darwin.memory(False)


def totalMemory() raises -> Int64:
    comptime if _LINUX:
        return os_linux.totalMemory()
    else:
        return os_darwin.totalMemory()


def systemUptime() -> Float64:
    comptime if _LINUX:
        return os_linux.systemUptime()
    else:
        return os_darwin.systemUptime()


def loadAverages() raises -> List[Float64]:
    comptime if _LINUX:
        return os_linux.loadAverages()
    else:
        return os_darwin.loadAverages()


def cpuSnapshot(
    mut models: List[String],
    mut speeds: List[UInt32],
    mut times: List[Float64]
) raises:
    comptime if _LINUX:
        os_linux.cpuSnapshot(models, speeds, times)
    else:
        os_darwin.cpuSnapshot(models, speeds, times)


def accountFolder() raises -> String: return getpwuid(getuid()).pw_dir


def machineName() raises -> String:
    var buffer = Array[UInt8, 256](fill=0)
    if external_call["gethostname", Int32](buffer.unsafe_ptr(), Int(255)) != 0:
        var code = errno()
        raise failure("gethostname", code)
    return c_string(Span(buffer))


def unameField(which: Int32) raises -> String:
    var buffer = Array[UInt8, _UTS_SIZE](fill=0)
    if external_call["uname", Int32](buffer.unsafe_ptr()) != 0:
        var code = errno()
        raise failure("uname", code)
    var start = Int(which) * _WIDTH
    return c_string(Span(buffer)[start : start + _WIDTH])


def kernelMachine() raises -> String: return unameField(4)


def releaseName() raises -> String: return unameField(2)


def versionName() raises -> String: return unameField(3)


def systemName() raises -> String: return unameField(0)


@fieldwise_init
struct NetworkRow(Movable, Copyable):
    var _owner: UInt32
    var _address: String
    var _netmask: String
    var _family: Int32
    var _mac: String
    var _internal: Bool
    var _scope: Optional[UInt32]

    def owner(self) -> UInt32: return self._owner
    def address(self) -> String: return self._address
    def netmask(self) -> String: return self._netmask
    def family(self) -> Int32: return self._family
    def mac(self) -> String: return self._mac
    def internal(self) -> Bool: return self._internal
    def scope(self) -> Optional[UInt32]: return self._scope


def _name_index(names: List[Int], address: Int) -> Int:
    for j in range(len(names)):
        if same_c_text(address, names[j]):
            return j
    return -1


def _macs(head: Int, mut names: List[Int], mut macs: List[String]):
    var node = head
    while node != 0:
        var block = word_at(node, 24)
        if block != 0 and (dword_at(node, 16) & IFF_LIVE) == IFF_LIVE:
            var family = address_family(block)
            if family == AF_PACKET:
                var name = word_at(node, 8)
                if _name_index(names, name) < 0:
                    names.append(name)
                    macs.append(mac_text(block))
        node = word_at(node, 0)


def networkSnapshot(mut interfaceNames: List[String]) raises -> List[NetworkRow]:
    var slot = AddressSlot(0)
    if external_call["getifaddrs", Int32](Pointer(to=slot)) != 0:
        var code = errno()
        raise failure("getifaddrs", code)
    var head = slot.value
    var names = List[String]()
    var namePointers = List[Int]()
    var result = List[NetworkRow]()
    var macNames = List[Int]()
    var macs = List[String]()
    try:
        _macs(head, macNames, macs)
        var node = head
        while node != 0:
            var block = word_at(node, 24)
            if block != 0 and (dword_at(node, 16) & IFF_LIVE) == IFF_LIVE:
                var family = address_family(block)
                if family == AF_INET or family == AF_INET6:
                    var name = word_at(node, 8)
                    var index = _name_index(namePointers, name)
                    if index < 0:
                        index = len(names)
                        names.append(copied(name))
                        namePointers.append(name)
                    var macIndex = _name_index(macNames, name)
                    var mac = String(macs[macIndex]) if macIndex >= 0 else String("00:00:00:00:00:00")
                    var scope: Optional[UInt32] = None
                    if family == AF_INET6:
                        scope = dword_at(block, 24)
                    result.append(NetworkRow(
                        UInt32(index), address_text(block, family), address_text(word_at(node, 32), family),
                        Int32(4) if family == AF_INET else Int32(6), mac^,
                        (dword_at(node, 16) & IFF_LOOPBACK) != 0, scope
                    ))
            node = word_at(node, 0)
    finally:
        if head != 0:
            external_call["freeifaddrs", NoneType](Pointer[UInt8, ImmUnsafeAnyOrigin](unsafe_from_address=head))
    interfaceNames = names^
    return result^


def processId(pid: Int32) -> UInt32: return UInt32(Int64(pid) & 0xFFFFFFFF)


def processPriority(pid: Int32) raises -> Int32:
    clear_errno()
    var value = external_call["getpriority", Int32](Int32(0), processId(pid))
    if value == -1:
        var code = errno()
        if code != 0:
            raise failure("getpriority", code)
    return value


def setProcessPriority(pid: Int32, priority: Int32) raises:
    if external_call["setpriority", Int32](Int32(0), processId(pid), priority) != 0:
        var code = errno()
        raise failure("setpriority", code)


def accountDetails(
    mut username: String,
    mut uid: Int64,
    mut gid: Int64,
    mut shell: String,
    mut homedir: String
) raises:
    var entry = getpwuid(getuid())
    uid = Int64(entry.pw_uid)
    gid = Int64(entry.pw_gid)
    swap(username, entry.pw_name)
    swap(shell, entry.pw_shell)
    swap(homedir, entry.pw_dir)
