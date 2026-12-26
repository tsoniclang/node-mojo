# Linux x86-64, glibc. No program code runs in a child before exec.
from std.ffi import external_call
from ..system.context import environment_address
from ..system.descriptor import close_descriptor, O_CLOEXEC
from ..system.errors import EAGAIN, EINVAL, EINTR, ENOENT, ENOTDIR, errno, failure, terminated
from ..text.cstring import copied

comptime _Actions = Array[UInt64, 10]
comptime _Attributes = Array[UInt64, 42]


def _checked(code: Int32) raises:
    # posix_spawn and its setup routines return an errno value directly.
    if code:
        raise failure("spawn", code)


def code_name(code: Int32) -> String:
    var name = external_call["strerrorname_np", Int](code)
    return copied(name) if name else String("E", code)


def _cloexec(fd: Int32) raises -> Int32:
    if fd >= 3:
        return fd
    var higher = external_call["fcntl", Int32, num_fixed_args=2](fd, Int32(1030), Int32(3))
    if higher < 0:
        var code = errno()
        raise failure("fcntl", code)
    close_descriptor(fd)
    return higher


struct Pipes(Movable):
    var ends: Array[Int32, 3]

    def __init__(out self):
        self.ends = Array[Int32, 3](fill=-1)

    def __deinit__(deinit self):
        for fd in self.ends:
            if fd >= 0:
                close_descriptor(fd)

    def take(mut self, index: Int) -> Int32:
        var fd = self.ends[index]
        self.ends[index] = -1
        return fd

    def close(mut self, index: Int):
        if self.ends[index] >= 0:
            close_descriptor(self.take(index))


def _pipe(mut parent: Pipes, mut child: Pipes, index: Int) raises:
    var pair = Array[Int32, 2](fill=-1)
    if external_call["pipe2", Int32](pair.unsafe_ptr(), O_CLOEXEC) < 0:
        var code = errno()
        raise failure("pipe2", code)
    var input = Int(index == 0)
    parent.ends[index] = pair[input]
    child.ends[index] = pair[1 - input]
    parent.ends[index] = _cloexec(parent.ends[index])
    child.ends[index] = _cloexec(child.ends[index])
    var fd = parent.ends[index]
    var flags = external_call["fcntl", Int32, num_fixed_args=2](fd, Int32(3))
    if flags < 0 or external_call["fcntl", Int32, num_fixed_args=2](fd, Int32(4), flags | Int32(2048)) < 0:
        var code = errno()
        raise failure("fcntl", code)


struct Plan(Movable):
    var file: String
    var arguments: List[List[UInt8]]
    var environment: Optional[List[List[UInt8]]]
    var directory: List[UInt8]
    var modes: Array[String, 3]
    var detached: Bool
    var channel: Int32

    def __init__(out self, file: String, args: Span[String, _], cwd: Optional[Pointer[String, ImmUnsafeAnyOrigin]]) raises:
        if not file:
            raise Error("ERR_INVALID_ARG_VALUE: Empty executable")
        self.file = file
        self.arguments = List[List[UInt8]]()
        self.arguments.append(terminated(file))
        for arg in args:
            self.arguments.append(terminated(arg))
        self.environment = None
        self.directory = terminated(cwd.value()[]) if cwd else List[UInt8]()
        self.modes = ["pipe", "pipe", "pipe"]
        self.detached = False
        self.channel = -1

    def actions(
        self, mut setup: _Actions, mut parent: Pipes, mut child: Pipes
    ) raises:
        if self.channel >= 0:
            _checked(external_call["posix_spawn_file_actions_adddup2", Int32](
                setup.unsafe_ptr(), self.channel, self.channel
            ))
        if self.directory:
            _checked(external_call["posix_spawn_file_actions_addchdir_np", Int32](
                setup.unsafe_ptr(), self.directory.unsafe_ptr()
            ))
        for i in range(3):
            if self.modes[i] == "inherit":
                continue
            if self.modes[i] == "ignore":
                _checked(external_call["posix_spawn_file_actions_addopen", Int32](
                    setup.unsafe_ptr(), Int32(i), "/dev/null\0".as_bytes().unsafe_ptr(), Int32(2), UInt32(0)
                ))
            else:
                _pipe(parent, child, i)
                _checked(external_call["posix_spawn_file_actions_adddup2", Int32](
                    setup.unsafe_ptr(), child.ends[i], Int32(i)
                ))


def _settings(mut attrs: _Attributes, detached: Bool) raises:
    var empty = Array[UInt64, 16](fill=0)
    var defaults = Array[UInt64, 16](fill=0)
    _ = external_call["sigfillset", Int32](defaults.unsafe_ptr())
    _checked(external_call["posix_spawnattr_setsigdefault", Int32](attrs.unsafe_ptr(), defaults.unsafe_ptr()))
    _checked(external_call["posix_spawnattr_setsigmask", Int32](attrs.unsafe_ptr(), empty.unsafe_ptr()))
    var flags = Int16(0x0c | (0x80 if detached else 0))
    _checked(external_call["posix_spawnattr_setflags", Int32](attrs.unsafe_ptr(), flags))


def _pointers(values: List[List[UInt8]]) -> List[Int]:
    var addresses = List[Int](capacity=len(values) + 1)
    for value in values:
        addresses.append(Int(value.unsafe_ptr()))
    addresses.append(0)
    return addresses^


@fieldwise_init
struct _Invocation(Movable):
    var setup: _Actions
    var attrs: _Attributes
    var arguments: List[Int]
    var env: List[Int]
    var child: Pipes

    def launch(self, program: String, path: String, mut pid: Int32) raises -> Int32:
        var envp = Int(self.env.unsafe_ptr()) if self.env else environment_address()
        if "/" in program:
            return self.at(program, envp, pid)
        var denied = False
        for folder in path.split(":"):
            var candidate = String(folder) + "/" + program if folder else program.copy()
            var code = self.at(candidate, envp, pid)
            if code == 13:
                denied = True
            elif code != ENOENT and code != ENOTDIR:
                return code
        return Int32(13) if denied else ENOENT

    def at(self, name: String, envp: Int, mut pid: Int32) raises -> Int32:
        var path = terminated(name)
        return external_call["posix_spawn", Int32](
            Pointer(to=pid), path.unsafe_ptr(), self.setup.unsafe_ptr(), self.attrs.unsafe_ptr(),
            self.arguments.unsafe_ptr(), envp
        )


def launch(plan: Plan, path: String, mut parent: Pipes, mut pid: Int32) raises -> Int32:
    var env = _pointers(plan.environment.value()) if plan.environment else List[Int]()
    # Each dup2 action needs its source descriptor right through posix_spawn.
    var run = _Invocation(_Actions(fill=0), _Attributes(fill=0), _pointers(plan.arguments), env^, Pipes())
    _checked(external_call["posix_spawn_file_actions_init", Int32](run.setup.unsafe_ptr()))
    try:
        plan.actions(run.setup, parent, run.child)
        _checked(external_call["posix_spawnattr_init", Int32](run.attrs.unsafe_ptr()))
        try:
            _settings(run.attrs, plan.detached)
            return run.launch(plan.file, path, pid)
        finally:
            _ = external_call["posix_spawnattr_destroy", Int32](run.attrs.unsafe_ptr())
    finally:
        _ = external_call["posix_spawn_file_actions_destroy", Int32](run.setup.unsafe_ptr())


def _wait(kind: Int32, number: Int32) raises -> Int32:
    # siginfo_t is 128 bytes on Linux x86-64. si_code at 8, si_status at 24.
    var info = Array[Int32, 32](fill=0)
    while external_call["waitid", Int32](kind, number, info.unsafe_ptr(), Int32(4)) != 0:
        var code = errno()
        if code != EINTR:
            raise failure("waitid", code)
    return info[6] if info[2] == 1 else -info[6]


struct Process(Movable):
    var pid: Int32
    var fd: Int32
    var status: Optional[Int32]
    var error: String
    var pipes: Pipes
    var killed: Bool
    var outputs: Array[List[UInt8], 2]
    var limit: Int
    var signal: Int32

    def __init__(out self, plan: Plan, path: String, limit: Int, signal: Int32) raises:
        self.fd = -1
        self.pid = -1
        self.killed = False
        self.pipes = Pipes()
        self.status = None
        self.outputs = [List[UInt8](), List[UInt8]()]
        self.limit = limit
        self.signal = signal
        self.error = ""
        var code = launch(plan, path, self.pipes, self.pid)
        if code != 0:
            self.error = code_name(code)
            self.pid = -1
            for i in range(3):
                self.pipes.close(i)
            return
        self.fd = external_call["pidfd_open", Int32](self.pid, UInt32(0))
        if self.fd < 0:
            var saved = errno()
            _ = external_call["kill", Int32](self.pid, Int32(9))
            _ = _wait(1, self.pid)
            raise failure("pidfd_open", saved)

    def __deinit__(deinit self):
        if self.fd >= 0:
            close_descriptor(self.fd)

    def wait(mut self) raises:
        if self.fd >= 0:
            self.status = _wait(3, self.fd)
            close_descriptor(self.fd)
            self.fd = -1

    def send(mut self, signal: Int32) raises -> Bool:
        if self.fd < 0:
            return False
        if external_call["pidfd_send_signal", Int32](self.fd, signal, Int(0), UInt32(0)) < 0:
            var code = errno()
            if code == 3:
                return False
            raise failure("pidfd_send_signal", code)
        self.killed = True
        return True
