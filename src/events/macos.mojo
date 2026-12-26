from .signals import Signals
from std.ffi import external_call
from tsonic_runtime.poller import keep
from tsonic_runtime.kqueue import Event, queue, change, events, add, delete
from ..system.descriptor import close_descriptor
from ..system.errors import EINTR, EINVAL, errno, failure

comptime _SIGNAL = Int16(-6)


def receive(number: Int32) abi("C"):
    # The kqueue records delivery. Suppress the default action without
    # discarding SIGCHLD status or running a callback on a signal stack.
    pass


@fieldwise_init
struct Disposition(Movable):
    var handler: Int
    var mask: UInt32
    var flags: Int32


def _bit(number: Int32) -> UInt64:
    return UInt64(1) << UInt64(number - 1)


struct SignalSet(Signals):
    var descriptor: Int32
    var saved: Dict[Int32, Disposition]
    var batch: UInt64
    var watching: Bool

    def __init__(out self):
        self.descriptor = -1
        self.saved = {}
        self.batch = 0
        self.watching = False

    def __deinit__(deinit self):
        if self.descriptor >= 0:
            close_descriptor(self.descriptor)

    def has(self, number: Int32) -> Bool:
        return number in self.saved

    def empty(self) -> Bool:
        return not self.saved

    def fd(self) -> Int32:
        return self.descriptor

    def install(mut self, number: Int32) raises -> Bool:
        if number < 1 or number > 31:
            raise failure("sigaction", EINVAL)
        if number in self.saved:
            return False
        if self.descriptor < 0:
            self.descriptor = queue()
            if self.descriptor < 0:
                var code = errno()
                raise failure("kqueue", code)
        var handler = receive
        var action = Disposition(Pointer(to=handler).unsafe_bitcast[Int]()[], 0, 2)  # SA_RESTART
        var old = Disposition(0, 0, 0)
        if external_call["sigaction", Int32](number, Pointer(to=action), Pointer(to=old)) < 0:
            var code = errno()
            raise failure("sigaction", code)
        var result = change(self.descriptor, Event(Int(number), _SIGNAL, add))
        if result:
            _ = external_call["sigaction", Int32](number, Pointer(to=old), Pointer(to=action))
            raise failure("kevent", result)
        self.saved[number] = old^
        if self.watching:
            return False
        self.watching = True
        return True

    def restore(mut self, number: Int32) -> Int32:
        var old = self.saved.pop(number, Disposition(0, 0, 0))
        var unused = Disposition(0, 0, 0)
        self.batch &= ~_bit(number)
        var result = change(self.descriptor, Event(Int(number), _SIGNAL, delete))
        if external_call["sigaction", Int32](number, Pointer(to=old), Pointer(to=unused)) < 0:
            return errno()
        return result

    def take(mut self) raises -> Int32:
        if not self.saved:
            self.watching = False
            return -1
        if not self.batch:
            self.batch = self._ready()
        if not self.batch:
            return 0
        var number = Int32(1)
        while not (self.batch & _bit(number)):
            number += 1
        self.batch &= ~_bit(number)
        return number

    def _ready(self) raises -> UInt64:
        var rows = Array[Event, 31](fill=Event(0, 0, 0))
        var timeout = Array[Int64, 2](fill=0)
        while True:
            var count = events(self.descriptor, rows.unsafe_ptr(), 31, Int(timeout.unsafe_ptr()))
            keep(timeout)
            if count >= 0:
                var mask = UInt64(0)
                for i in range(Int(count)):
                    var number = Int32(rows[i].ident)
                    if number in self.saved:
                        mask |= _bit(number)
                return mask
            var code = errno()
            if code != EINTR:
                raise failure("kevent", code)
