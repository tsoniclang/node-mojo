# The native modules of the installed node: package.
from std.sys import size_of
from std.sys.info import CompilationTarget


def _linux() -> Bool:
    comptime assert CompilationTarget.is_linux() and CompilationTarget.is_x86() and size_of[Int]() == 8, "node-mojo needs Linux x86-64 for the stat layout, system record offsets and constants"
    return True


comptime _checked = _linux()
