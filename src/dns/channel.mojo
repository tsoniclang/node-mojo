from std.ffi import OwnedDLHandle, RTLD
from std.memory import ArcPointer
from tsonic_runtime.task import Signal
from ..network.address import NativeAddress, addressFamily, numericAddress
from ..text.cstring import copied
from ..system.libraries import CARES


def check(status: Int32) raises:
    if not status:
        return
    var names = (
        "ENODATA", "EFORMERR", "ESERVFAIL", "ENOTFOUND", "ENOTIMP", "EREFUSED", "EBADQUERY", "EBADNAME",
        "EBADFAMILY", "EBADRESP", "ECONNREFUSED", "ETIMEOUT", "EOF", "EFILE", "ENOMEM", "EDESTRUCTION",
        "EBADSTR", "EBADFLAGS", "ENONAME", "EBADHINTS", "ENOTINITIALIZED", "ELOADIPHLPAPI",
        "EADDRGETNETWORKPARAMS", "ECANCELLED", "ESERVICE", "ENOSERVER"
    )
    comptime for index in range(26):
        if status == Int32(index + 1):
            raise Error(String(names[index], ": DNS query failed"))
    raise Error(String("EUNKNOWN: c-ares status ", status))


comptime _Free = def(Int) thin abi(.c)
comptime _Copy = def(Int) thin abi(.c) -> Int
comptime _End = def() thin abi(.c)


def _symbol[F: TrivialRegisterPassable](library: OwnedDLHandle, name: String) raises -> F:
    var address = library.get_symbol[NoneType](name)
    if not address:
        raise Error("Missing c-ares symbol " + name)
    var value = address.value()
    return Pointer(to=value).unsafe_bitcast[F]()[]


struct Library(Movable):
    var handle: OwnedDLHandle
    var destroy: _Free
    var dispose: _Free
    var free: _Free
    var duplicate: _Copy
    var finish: _End

    def __init__(out self) raises:
        self.handle = OwnedDLHandle(CARES, RTLD.NOW | RTLD.NODELETE)
        self.destroy = _symbol[_Free](self.handle, "ares_destroy")
        self.dispose = _symbol[_Free](self.handle, "ares_dns_record_destroy")
        self.free = _symbol[_Free](self.handle, "ares_free_string")
        self.duplicate = _symbol[_Copy](self.handle, "ares_dns_record_duplicate")
        var cleanup = _symbol[_End](self.handle, "ares_library_cleanup")
        var start = self.handle.get_function[Int32]("ares_library_init")
        check(start(Int32(3)))
        self.finish = cleanup

    def __deinit__(deinit self):
        self._cleanup()

    def _cleanup(self):
        self.finish()


struct Context(Movable):
    var duplicate: _Copy
    var answer: Int
    var status: Int32
    var sockets: List[Int32]
    var wake: Optional[Signal]
    var cancelled: Bool

    def __init__(out self, duplicate: _Copy):
        self.duplicate = duplicate
        self.answer = 0
        self.status = -1
        self.sockets = {}
        self.wake = None
        self.cancelled = False

    def interest(mut self, fd: Int32, live: Bool):
        for i in range(len(self.sockets)):
            if self.sockets[i] == fd:
                if not live:
                    _ = self.sockets.pop(i)
                return
        if live:
            self.sockets.append(fd)


comptime _Context = Pointer[Context, MutUnsafeUntrackedOrigin]


def _socket(context: _Context, fd: Int32, input_fd: Int32, output_fd: Int32) abi(.c):
    # File descriptors are nonnegative. Their complements identify the write wait.
    context[].interest(fd, input_fd != 0)
    context[].interest(~fd, output_fd != 0)


def _done(context: _Context, status: Int32, timeouts: Int, reply: Int) abi(.c):
    context[].status = status
    if not status and reply:
        context[].answer = context[].duplicate(reply)
        if not context[].answer:
            context[].status = 15  # ARES_ENOMEM


# The 64-bit ares_options prefix on both systems. Unused fields stay zero, their mask bits clear.
struct _Options(Movable):
    var flags: Int32
    var timeout: Int32
    var tries: Int32
    var ndots: Int32
    var ports: UInt32
    var send_buffer: Int32
    var receive_buffer: Int32
    var servers: Int
    var nservers: Int32
    var domains: Int
    var ndomains: Int32
    var lookups: Int
    var callback: def(_Context, Int32, Int32, Int32) thin abi(.c)
    var context: _Context
    var unused: Array[Int, 9]

    def __init__(out self, timeout: Int32, tries: Int32, context: _Context):
        self.flags = 0
        self.timeout = timeout
        self.tries = tries
        self.ndots = 0
        self.ports = 0
        self.send_buffer = 0
        self.receive_buffer = 0
        self.servers = 0
        self.nservers = 0
        self.domains = 0
        self.ndomains = 0
        self.lookups = 0
        self.callback = _socket
        self.context = context
        self.unused = Array[Int, 9](fill=0)


struct Settings(Movable):
    var timeout: Int32
    var tries: Int32
    var servers: Optional[String]
    var ipv4: Optional[NativeAddress]
    var ipv6: Optional[NativeAddress]
    var library: Optional[ArcPointer[Library]]
    var active: List[ArcPointer[Context]]

    def __init__(out self, timeout: Int32 = -1, tries: Int32 = 4):
        self.timeout = timeout
        self.tries = tries
        self.servers = None
        self.ipv4 = None
        self.ipv6 = None
        self.library = None
        self.active = {}

    def load(mut self) raises -> ArcPointer[Library]:
        if not self.library:
            self.library = ArcPointer(Library())
        return self.library.value()

    def bind(self, lib: OwnedDLHandle, channel: Int) raises:
        if self.ipv4:
            var bind4 = lib.get_function[NoneType]("ares_set_local_ip4")
            ref data = self.ipv4.value().state[].data
            var host = UInt32(0)
            for i in range(4, 8):
                host = (host << 8) | UInt32(data[i])
            bind4(channel, host)
        if self.ipv6:
            var bind6 = lib.get_function[NoneType]("ares_set_local_ip6")
            bind6(channel, self.ipv6.value().state[].data.unsafe_ptr().unsafe_offset(8))


def _open(lib: OwnedDLHandle, settings: Settings, context: ArcPointer[Context]) raises -> Int:
    var init = lib.get_function[Int32]("ares_init_options")
    var address = Pointer(to=context[]).unsafe_origin_cast[MutUnsafeUntrackedOrigin]()
    var options = _Options(settings.timeout, settings.tries, address)
    var mask = Int32((1 << 2) | (1 << 9))  # TRIES, SOCK_STATE_CB
    if settings.timeout >= 0:
        mask |= 1 << 13  # TIMEOUTMS
    var channel = 0
    check(init(Pointer(to=channel), Pointer(to=options), mask))
    return channel


def _reverse(lib: Library, name: String) raises -> String:
    var parse = lib.handle.get_function[Int]("ares_dns_pton")
    var to_ptr = lib.handle.get_function[Int]("ares_dns_addr_to_ptr")
    var addr = Array[Int32, 5](fill=0)  # ares_addr family and 16 address bytes
    var length = 0
    if not parse(name.as_bytes().unsafe_ptr(), addr.unsafe_ptr(), Pointer(to=length)):
        raise Error("EINVAL: Invalid IP address")
    var text = to_ptr(addr.unsafe_ptr())
    if not text:
        raise Error("ENOMEM: Missing reverse query name")
    var result = copied(text)
    lib.free(text)
    return result^


struct Channel(Movable):
    var settings: ArcPointer[Settings]
    var lib: ArcPointer[Library]
    var context: ArcPointer[Context]
    var handle: Int

    def __init__(out self, settings: ArcPointer[Settings]) raises:
        self.settings = settings
        self.lib = settings[].load()
        self.context = ArcPointer(Context(self.lib[].duplicate))
        self.handle = _open(self.lib[].handle, settings[], self.context)

    def configure(self) raises:
        self.settings[].bind(self.lib[].handle, self.handle)
        if self.settings[].servers:
            self.set_servers(self.settings[].servers.value())

    def set_servers(self, servers: String) raises:
        var apply = self.lib[].handle.get_function[Int32]("ares_set_servers_csv")
        if apply(self.handle, servers.as_bytes().unsafe_ptr()) != 0:
            raise Error("ERR_INVALID_IP_ADDRESS: Invalid DNS server address")

    def servers(self) raises -> List[String]:
        var get = self.lib[].handle.get_function[Int]("ares_get_servers_csv")
        var address = get(self.handle)
        if not address:
            return []
        var entries = copied(address)
        self.lib[].free(address)
        var result = List[String]()
        for server in entries.split(","):
            var name = String(server)
            if server.endswith(":53"):
                name = String(server[byte=:-3])
                if name.startswith("[") and name.endswith("]"):
                    name = String(server[byte=1:-4])
            if name:
                result.append(name^)
        return result^

    def start(self, name: String, kind: Int32) raises:
        if "\0" in name:
            raise Error("EINVAL: Invalid DNS query name")
        self.configure()
        var query = self.lib[].handle.get_function[Int32]("ares_query_dnsrec")
        var target = name + "\0"
        if not kind:
            target = _reverse(self.lib[], target) + "\0"
        self.settings[].active.append(self.context)
        check(query(
            self.handle, target.as_bytes().unsafe_ptr(), Int32(1), kind if kind else Int32(12),
            _done, Pointer(to=self.context[]), Int(0)
        ))

    def timeout(self) raises -> UInt64:
        var next = self.lib[].handle.get_function[Int]("ares_timeout")
        var interval = Array[Int, 2](fill=0)
        if not next(self.handle, Int(0), interval.unsafe_ptr()):
            raise Error("EBADRESP: No pending DNS request")
        return UInt64(interval[0]) * 1_000_000_000 + UInt64(interval[1]) * 1_000

    def process(self, index: UInt32) raises:
        if self.context[].cancelled:
            raise Error("ECANCELLED: DNS query cancelled")
        self.context[].wake = None
        var input_fd = Int32(-1)
        var output_fd = Int32(-1)
        if index:
            var fd = self.context[].sockets[Int(index) - 1]
            if fd >= 0:
                input_fd = fd
            else:
                output_fd = ~fd
        var step = self.lib[].handle.get_function[NoneType]("ares_process_fd")
        step(self.handle, input_fd, output_fd)

    def __deinit__(deinit self):
        self._close()

    def _close(self):
        ref active = self.settings[].active
        for i in range(len(active)):
            if active[i] is self.context:
                _ = active.pop(i)
                break
        self.lib[].destroy(self.handle)
        if self.context[].answer:
            self.lib[].dispose(self.context[].answer)
