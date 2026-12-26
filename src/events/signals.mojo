from std.sys.info import CompilationTarget
from .linux import SignalSet as LinuxSignals, receive as linux_handler
from .macos import SignalSet as MacSignals, receive as mac_handler


trait Signals(Movable, Deinitable):
    def __init__(out self):
        ...

    def has(self, number: Int32) -> Bool:
        ...

    def empty(self) -> Bool:
        ...

    def fd(self) -> Int32:
        ...

    def install(mut self, number: Int32) raises -> Bool:
        ...

    def restore(mut self, number: Int32) -> Int32:
        ...

    def take(mut self) raises -> Int32:
        ...


comptime SignalSet: Signals = LinuxSignals if CompilationTarget.is_linux() else MacSignals


def receive(number: Int32) abi("C"):
    comptime if CompilationTarget.is_linux():
        linux_handler(number)
    else:
        mac_handler(number)
