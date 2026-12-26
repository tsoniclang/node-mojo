# Shared POSIX launch plan. No program code runs in a child before exec.
from std.ffi import external_call
from std.sys.info import CompilationTarget
from ..system.context import environment_address
from ..system.descriptor import close_descriptor, F_DUPFD_CLOEXEC, set_nonblocking, StatBuffer, mode_of
from ..system.errors import ENOENT, ENOTDIR, errno, failure, terminated
from ..system.errno import code_name
from .linux import Linux
from .macos import MacOS

comptime Actions = Array[UInt64, 10 if CompilationTarget.is_linux() else 1]
comptime _Attributes = Array[UInt64, 42 if CompilationTarget.is_linux() else 1]
# Darwin sigset_t takes the low 32 bits of the one aligned word.
comptime SignalSet = Array[UInt64, 16 if CompilationTarget.is_linux() else 1]


trait Spawn:
    @staticmethod
    def defaults() -> SignalSet:
        ...

    @staticmethod
    def pipe() raises -> Array[Int32, 2]:
        ...

    @staticmethod
    def inherit(mut setup: Actions, fd: Int32) -> Int32:
        ...

    @staticmethod
    def standard(mut setup: Actions, fd: Int32) -> Int32:
        ...

    @staticmethod
    def flags(detached: Bool) -> Int16:
        ...

    @staticmethod
    def monitor(pid: Int32, mut status: Optional[Int32]) raises -> Int32:
        ...

    @staticmethod
    def wait(pid: Int32, fd: Int32) raises -> Int32:
        ...

    @staticmethod
    def send(pid: Int32, fd: Int32, signal: Int32) raises -> Bool:
        ...


comptime Platform: Spawn = Linux if CompilationTarget.is_linux() else MacOS


def _checked(code: Int32) raises:
    # posix_spawn and its setup routines return an errno value directly.
    if code:
        raise failure("spawn", code)


def _cloexec(fd: Int32) raises -> Int32:
    if fd >= 3:
        return fd
    var higher = external_call["fcntl", Int32, num_fixed_args=2](fd, F_DUPFD_CLOEXEC, Int32(3))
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
    var pair = Platform.pipe()
    var input = Int(index == 0)
    parent.ends[index] = pair[input]
    child.ends[index] = pair[1 - input]
    parent.ends[index] = _cloexec(parent.ends[index])
    child.ends[index] = _cloexec(child.ends[index])
    set_nonblocking(parent.ends[index])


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
        self, mut setup: Actions, mut parent: Pipes, mut child: Pipes
    ) raises:
        if self.channel >= 0:
            _checked(Platform.inherit(setup, self.channel))
        if self.directory:
            _checked(external_call["posix_spawn_file_actions_addchdir_np", Int32](
                setup.unsafe_ptr(), self.directory.unsafe_ptr()
            ))
        for i in range(3):
            if self.modes[i] == "inherit":
                _checked(Platform.standard(setup, Int32(i)))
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
    var empty = SignalSet(fill=0)
    var defaults = Platform.defaults()
    _checked(external_call["posix_spawnattr_setsigdefault", Int32](attrs.unsafe_ptr(), defaults.unsafe_ptr()))
    _checked(external_call["posix_spawnattr_setsigmask", Int32](attrs.unsafe_ptr(), empty.unsafe_ptr()))
    var flags = Platform.flags(detached)
    _checked(external_call["posix_spawnattr_setflags", Int32](attrs.unsafe_ptr(), flags))


def _pointers(values: List[List[UInt8]]) -> List[Int]:
    var addresses = List[Int](capacity=len(values) + 1)
    for value in values:
        addresses.append(Int(value.unsafe_ptr()))
    addresses.append(0)
    return addresses^


@fieldwise_init
struct _Invocation(Movable):
    var setup: Actions
    var attrs: _Attributes
    var arguments: List[Int]
    var env: List[Int]
    var child: Pipes

    def launch(self, program: String, path: String, directory: List[UInt8], mut pid: Int32) raises -> Int32:
        var envp = Int(self.env.unsafe_ptr()) if self.env else environment_address()
        if "/" in program:
            return self.at(program, envp, pid)
        var denied = False
        for folder in path.split(":"):
            var candidate = String(folder) + "/" + program if folder else program.copy()
            var code = self.at(candidate, envp, pid)
            if code == 13:
                denied = True
            elif code == ENOTDIR and directory:
                # A bad PATH entry is skippable. A failed chdir action applies
                # to every candidate, including a missing executable.
                var info = StatBuffer(fill=0)
                if external_call["stat", Int32](directory.unsafe_ptr(), info.unsafe_ptr()) != 0 or (
                    mode_of(info) & 0o170000
                ) != 0o040000:
                    return code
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
    var run = _Invocation(Actions(fill=0), _Attributes(fill=0), _pointers(plan.arguments), env^, Pipes())
    _checked(external_call["posix_spawn_file_actions_init", Int32](run.setup.unsafe_ptr()))
    try:
        plan.actions(run.setup, parent, run.child)
        _checked(external_call["posix_spawnattr_init", Int32](run.attrs.unsafe_ptr()))
        try:
            _settings(run.attrs, plan.detached)
            return run.launch(plan.file, path, plan.directory, pid)
        finally:
            _ = external_call["posix_spawnattr_destroy", Int32](run.attrs.unsafe_ptr())
    finally:
        _ = external_call["posix_spawn_file_actions_destroy", Int32](run.setup.unsafe_ptr())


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
        self.fd = Platform.monitor(self.pid, self.status)

    def __deinit__(deinit self):
        if self.fd >= 0:
            close_descriptor(self.fd)

    def wait(mut self) raises:
        if self.fd >= 0:
            self.status = Platform.wait(self.pid, self.fd)
            close_descriptor(self.fd)
            self.fd = -1

    def send(mut self, signal: Int32) raises -> Bool:
        if self.fd < 0:
            return False
        if not Platform.send(self.pid, self.fd, signal):
            return False
        self.killed = True
        return True
