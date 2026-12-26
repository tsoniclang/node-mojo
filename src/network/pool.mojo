from tsonic_runtime.shared import Shared, Weak, weakof, upgradeweak
from tsonic_runtime.fault import Failure
from tsonic_runtime.loop import Handler, Loop, now
from .socket import NativeSocket, socketClose
from .tls import NativeSession


@fieldwise_init
struct NativeIdle(ImplicitlyCopyable, Identifiable):
    var socket: NativeSocket
    var session: Optional[NativeSession]

    def __is__(self, other: Self) -> Bool:
        return self.socket is other.socket


@fieldwise_init
struct _Entry(Movable):
    var key: String
    var pair: NativeIdle
    var deadline: UInt64


@fieldwise_init
struct _Limits(ImplicitlyCopyable):
    var per_key: Int
    var total: Int
    var lifetime: UInt64
    var newest: Bool
    var evict: Bool


struct _Idle(Movable):
    var limits: _Limits
    var entries: List[_Entry]
    var armed: Bool

    def __init__(out self, limits: _Limits):
        self.limits = limits
        self.entries = []
        self.armed = False

    def remove(mut self, mut loop: Loop, index: Int):
        var old = self.entries.pop(index)
        socketClose(loop, old.pair.socket)

    def clear(mut self, mut loop: Loop):
        while self.entries:
            self.remove(loop, len(self.entries) - 1)

    def expire(mut self, mut loop: Loop, time: UInt64):
        if not self.limits.lifetime:
            return
        while self.entries and self.entries[0].deadline <= time:
            self.remove(loop, 0)

    def admit(mut self, mut loop: Loop, key: String) -> Bool:
        if not self.limits.per_key or not self.limits.total:
            return False
        var count = 0
        for i in range(len(self.entries) - 1, -1, -1):
            if self.entries[i].key == key:
                count += 1
                if count == self.limits.per_key:
                    if not self.limits.evict:
                        return False
                    self.remove(loop, i)
                    break
        if len(self.entries) == self.limits.total:
            if not self.limits.evict:
                return False
            self.remove(loop, 0)
        return True


def contents(owner: Shared[_Idle, False]) -> ref[MutUnsafeAnyOrigin] _Idle:
    # Bind the loop-local state to the lifetime of this strong owner.
    return Pointer(to=owner.block[].value).unsafe_origin_cast[MutUnsafeAnyOrigin]()[]


@fieldwise_init
struct _Expiry(Handler, not Deinitable):
    var pool: Weak[_Idle, False]

    def call(mut self, mut loop: Loop) raises Failure -> Optional[UInt64]:
        var owner = upgradeweak(self.pool)
        if not owner:
            return None
        ref state = contents(owner.value())
        var time = now()
        state.expire(loop, time)
        if state.entries:
            return state.entries[0].deadline - time
        state.armed = False
        return None

    def end(deinit self, mut loop: Loop) raises Failure:
        var owner = upgradeweak(self.pool)
        if owner:
            contents(owner.value()).clear(loop)


struct NativePool(ImplicitlyCopyable, Identifiable):
    var state: Shared[_Idle, False]

    def __init__(out self, per_key: UInt32, total: UInt32, lifetime: UInt64, newest: Bool, evict: Bool):
        self.state = Shared[_Idle, False](_Idle(_Limits(Int(per_key), Int(total), lifetime, newest, evict)))

    def __init__(out self, *, copy: Self):
        self.state = copy.state.copy()

    def __is__(self, other: Self) -> Bool:
        return self.state.block == other.state.block


def takeIdle(mut loop: Loop, pool: NativePool, key: String) -> Optional[NativeIdle]:
    ref state = contents(pool.state)
    state.expire(loop, now())
    for index in range(len(state.entries)):
        var i = len(state.entries) - 1 - index if state.limits.newest else index
        if state.entries[i].key == key:
            var entry = state.entries.pop(i)
            return entry.pair
    return None


def saveIdle(mut loop: Loop, pool: NativePool, key: String, socket: NativeSocket, var session: Optional[NativeSession]):
    ref state = contents(pool.state)
    var time = now()
    state.expire(loop, time)
    if not state.admit(loop, key):
        socketClose(loop, socket)
        return
    var delay = state.limits.lifetime
    state.entries.append(_Entry(key, NativeIdle(socket, session^), time + delay))
    if delay and not state.armed:
        state.armed = True
        _ = loop.call(delay, _Expiry(weakof(pool.state)))


def clearIdle(mut loop: Loop, pool: NativePool):
    contents(pool.state).clear(loop)


def makeRoom(mut loop: Loop, pool: NativePool, active: UInt32):
    ref state = contents(pool.state)
    while state.entries and len(state.entries) + Int(active) > state.limits.total:
        state.remove(loop, 0)


def idleSocket(pair: NativeIdle) -> NativeSocket:
    return pair.socket


def idleSession(pair: NativeIdle) -> Optional[NativeSession]:
    return pair.session
