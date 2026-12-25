from std.memory import ArcPointer
from tsonic_runtime.loop import Loop
from ..network.pool import NativePool, clearIdle
from ..network.socket import NativeSocket, socketClose


struct _Agent(Movable):
    var idle: NativePool
    var active: List[NativeSocket]
    var generation: UInt64

    def __init__(out self, idle: NativePool):
        self.idle = idle
        self.active = []
        self.generation = 0


@fieldwise_init
struct NativeAgent(ImplicitlyCopyable, Identifiable):
    var source: ArcPointer[_Agent]

    def __is__(self, other: Self) -> Bool:
        return self.source is other.source


def newAgent(free: UInt32, total: UInt32, timeout: UInt32, newest: Bool) -> NativeAgent:
    var pool = NativePool(free, total, UInt64(timeout) * 1_000_000, newest, False)
    return NativeAgent(ArcPointer(_Agent(pool)))


struct Globals(Defaultable, Movable):
    var http: NativeAgent
    var https: NativeAgent

    def __init__(out self):
        self.http = newAgent(256, 0xffff_ffff, 5000, True)
        self.https = newAgent(256, 0xffff_ffff, 5000, True)


def globalPool(mut pools: Globals, secure: Bool) -> NativeAgent:
    return pools.https if secure else pools.http


def idlePool(agent: NativeAgent) -> NativePool:
    return agent.source[].idle


def generation(agent: NativeAgent) -> UInt64:
    return agent.source[].generation


def track(agent: NativeAgent, socket: NativeSocket):
    agent.source[].active.append(socket)


def untrack(agent: NativeAgent, socket: NativeSocket):
    ref active = agent.source[].active
    for i in range(len(active)):
        if active[i] is socket:
            _ = active.pop(i)
            return


def destroy(mut loop: Loop, agent: NativeAgent):
    ref state = agent.source[]
    state.generation += 1
    clearIdle(loop, state.idle)
    while state.active:
        socketClose(loop, state.active.pop())
