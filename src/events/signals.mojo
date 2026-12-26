from std.sys.info import CompilationTarget
from .linux import SignalSet as LinuxSignals, receive as linux_handler
from .macos import SignalSet as MacSignals, receive as mac_handler

comptime SignalSet = LinuxSignals if CompilationTarget.is_linux() else MacSignals


def receive(number: Int32) abi("C"):
    comptime if CompilationTarget.is_linux():
        linux_handler(number)
    else:
        mac_handler(number)
