# The native modules of the installed node: package.
from std.sys import size_of
from std.sys.info import CompilationTarget


def supported() -> Bool:
    comptime linux = CompilationTarget.is_linux() and CompilationTarget.is_x86()
    comptime mac = CompilationTarget.is_macos() and CompilationTarget.is_apple_silicon()
    comptime assert (linux or mac) and size_of[Int]() == 8, "node-mojo needs Linux x86-64 or macOS arm64"
    return True


comptime _checked = supported()
