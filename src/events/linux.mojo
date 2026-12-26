from .signals import Signals
from std.atomic import Atomic
from std.ffi import external_call, get_errno, set_errno
from std.sys import inlined_assembly
from ..system.errors import EAGAIN, EINTR, EINVAL, errno, failure


# Linux x86-64. Handlers may run on any thread, including during teardown.
struct Words(Movable):
    var pending: Atomic[UInt64]
    var descriptor: Atomic[Int64]


@always_inline
def cell() -> Pointer[Words, MutUnsafeAnyOrigin]:
    var at = inlined_assembly[
        ".comm tsonic_node_signal,16,8\n\tleaq tsonic_node_signal(%rip), $0",
        Int,
        constraints="=r",
        has_side_effect=False,
    ]()
    return Pointer[Words, MutUnsafeAnyOrigin](unsafe_from_address=at)


@always_inline
def _bit(number: Int32) -> UInt64:
    return UInt64(1) << UInt64(number - 1)


def receive(number: Int32) abi("C"):
    var saved = get_errno()
    var words = cell()
    var previous = words[].pending.load()
    var flag = _bit(number)
    while not words[].pending.compare_exchange(previous, previous | flag):
        pass
    var descriptor = Int32(words[].descriptor.load())
    var one = UInt64(1)
    while external_call["write", Int](descriptor, Pointer(to=one), UInt64(8)) < 0:
        if errno() != EINTR:
            break
    set_errno(saved)


# glibc struct sigaction. The flags field is followed by four bytes of padding.
@fieldwise_init
struct Disposition(Movable):
    var handler: Int
    var mask: Array[UInt64, 16]
    var flags: Int32
    var padding: Int32
    var restorer: Int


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

    def has(self, number: Int32) -> Bool:
        return number in self.saved

    def empty(self) -> Bool:
        return not self.saved

    def fd(self) -> Int32:
        return self.descriptor

    def install(mut self, number: Int32) raises -> Bool:
        if number < 1 or number > 64:
            raise failure("sigaction", EINVAL)
        if number in self.saved:
            return False
        var words = cell()
        if self.descriptor < 0:
            self.descriptor = external_call["eventfd", Int32](UInt32(0), Int32(0o2004000))
            if self.descriptor < 0:
                var code = errno()
                raise failure("eventfd", code)
            words[].descriptor.store(Int64(self.descriptor))
        var previous = words[].pending.load()
        while not words[].pending.compare_exchange(previous, previous & ~_bit(number)):
            pass
        var handler = receive
        var action = Disposition(
            Pointer(to=handler).unsafe_bitcast[Int]()[], Array[UInt64, 16](fill=0), 0x10000000, 0, 0
        )
        var old = Disposition(0, Array[UInt64, 16](fill=0), 0, 0, 0)
        if external_call["sigaction", Int32](number, Pointer(to=action), Pointer(to=old)) < 0:
            var code = errno()
            raise failure("sigaction", code)
        self.saved[number] = old^
        if self.watching:
            return False
        self.watching = True
        return True

    def restore(mut self, number: Int32) -> Int32:
        var old = self.saved.pop(number, Disposition(0, Array[UInt64, 16](fill=0), 0, 0, 0))
        var unused = Disposition(0, Array[UInt64, 16](fill=0), 0, 0, 0)
        self.batch &= ~_bit(number)
        if external_call["sigaction", Int32](number, Pointer(to=old), Pointer(to=unused)) < 0:
            return errno()
        return 0

    def take(mut self) raises -> Int32:
        if not self.saved:
            self.watching = False
            return -1
        while not self.batch:
            var count = UInt64(0)
            if external_call["read", Int](self.descriptor, Pointer(to=count), UInt64(8)) < 0:
                var code = errno()
                if code == EAGAIN:
                    return 0
                if code == EINTR:
                    continue
                raise failure("read", code)
            var words = cell()
            var pending = words[].pending.load()
            while not words[].pending.compare_exchange(pending, 0):
                pass
            self.batch = pending
        var number = Int32(1)
        while not (self.batch & _bit(number)):
            number += 1
        self.batch &= ~_bit(number)
        return number
