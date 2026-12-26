# Signal names follow the public order. Keep distinct names for aliases.
from std.builtin.globals import global_constant
from std.sys.info import CompilationTarget

comptime _linux = CompilationTarget.is_linux()
comptime _Row = Tuple[StaticString, Int32]
comptime _rows: Array[_Row, 34] = [
    (StaticString("SIGHUP"), Int32(1)),
    (StaticString("SIGINT"), Int32(2)),
    (StaticString("SIGQUIT"), Int32(3)),
    (StaticString("SIGILL"), Int32(4)),
    (StaticString("SIGTRAP"), Int32(5)),
    (StaticString("SIGABRT"), Int32(6)),
    (StaticString("SIGIOT"), Int32(6)),
    (StaticString("SIGBUS"), Int32(7 if _linux else 10)),
    (StaticString("SIGFPE"), Int32(8)),
    (StaticString("SIGKILL"), Int32(9)),
    (StaticString("SIGUSR1"), Int32(10 if _linux else 30)),
    (StaticString("SIGSEGV"), Int32(11)),
    (StaticString("SIGUSR2"), Int32(12 if _linux else 31)),
    (StaticString("SIGPIPE"), Int32(13)),
    (StaticString("SIGALRM"), Int32(14)),
    (StaticString("SIGTERM"), Int32(15)),
    (StaticString("SIGCHLD"), Int32(17 if _linux else 20)),
    (StaticString("SIGSTKFLT"), Int32(16 if _linux else 0)),
    (StaticString("SIGCONT"), Int32(18 if _linux else 19)),
    (StaticString("SIGSTOP"), Int32(19 if _linux else 17)),
    (StaticString("SIGTSTP"), Int32(20 if _linux else 18)),
    (StaticString("SIGTTIN"), Int32(21)),
    (StaticString("SIGTTOU"), Int32(22)),
    (StaticString("SIGURG"), Int32(23 if _linux else 16)),
    (StaticString("SIGXCPU"), Int32(24)),
    (StaticString("SIGXFSZ"), Int32(25)),
    (StaticString("SIGVTALRM"), Int32(26)),
    (StaticString("SIGPROF"), Int32(27)),
    (StaticString("SIGWINCH"), Int32(28)),
    (StaticString("SIGIO"), Int32(29 if _linux else 23)),
    (StaticString("SIGPOLL"), Int32(29 if _linux else 0)),
    (StaticString("SIGPWR"), Int32(30 if _linux else 0)),
    (StaticString("SIGINFO"), Int32(0 if _linux else 29)),
    (StaticString("SIGSYS"), Int32(31 if _linux else 12)),
]


def _indices() -> Array[Int, 33 if _linux else 31]:
    var ids = Array[Int, 33 if _linux else 31](fill=0)
    var index = 0
    comptime for i in range(len(_rows)):
        comptime value = _rows[i][1]
        if value:
            ids[index] = i
            index += 1
    return ids^


comptime _active = _indices()


def signal_count() -> Int:
    comptime count = len(_active)
    return count


def signal_row(index: Int) -> Tuple[String, Int32]:
    ref ids = global_constant[_active]()
    ref row = global_constant[_rows]()[ids[index]]
    return (String(row[0]), row[1])


def _number(name: StaticString) -> Int32:
    comptime for i in range(len(_rows)):
        comptime key = _rows[i][0]
        comptime value = _rows[i][1]
        if key == name:
            return value
    return 0


comptime SIGURG = _number("SIGURG")
comptime SIGWINCH = _number("SIGWINCH")
