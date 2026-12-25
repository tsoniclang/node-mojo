import { Deliveries, Entry, Listeners, emitError } from "../events/transport";
import { SocketHandle } from "../net/socket";
import { Decoder } from "../network/framing";
import { Format } from "../network/headers";
import type { Duplex } from "../stream";
import { Deadline } from "./deadline";
import { Exchange, Input, IncomingMessageHandle, headersOf } from "./handles";
import { Headers } from "./headers";
import { IncomingMessage } from "./incoming";
import { Writer, write, inform } from "./outgoing";
import { ServerResponse, ServerResponseHandle } from "./response";
import { ServerOptions } from "./options";
import { asDuplex } from "./upgrade";

type Request = (request: owned<IncomingMessage>, response: owned<ServerResponse>) => Task<void>;
type Upgrade = (request: owned<IncomingMessage>, socket: owned<Duplex>, head: owned<uint8[]>) => Task<void>;
type ClientError = (error: Error, socket: Duplex) => void;

class Peer {
    readonly id: uint64;
    readonly socket: SocketHandle;
    readonly idle: Atomic<boolean>;
    readonly upgraded: Atomic<boolean>;

    constructor(socket: owned<SocketHandle>, id: uint64) {
        this.id = id;
        this.socket = move(socket);
        this.idle = new Atomic<boolean>(true);
        this.upgraded = new Atomic<boolean>(false);
    }
}

export class Registry {
    readonly next: Atomic<uint64>;
    readonly keepAlive: Atomic<uint32>;
    readonly headers: Atomic<uint32>;
    readonly request: Atomic<uint32>;
    readonly timeout: Atomic<uint32>;
    readonly fields: Atomic<uint32>;
    readonly maximum: Atomic<uint32>;
    readonly requests: Listeners<Request>;
    readonly continues: Listeners<Request>;
    readonly expectations: Listeners<Request>;
    readonly upgrades: Listeners<Upgrade>;
    readonly tunnels: Listeners<Upgrade>;
    readonly clientErrors: Listeners<ClientError>;
    readonly timeouts: Listeners<(socket: Duplex) => void>;
    readonly errors: Listeners<(error: Error) => void>;
    readonly closing: Atomic<boolean>;
    private readonly peers: Mutex<Shared<Peer>[]>;

    constructor(options: ServerOptions, errors: Listeners<(error: Error) => void>) {
        const request = options.requestTimeout ?? 300000;
        const headers = options.headersTimeout ?? (request < 60000 ? request : 60000);
        if (request > 0 && headers > request) throw new Error("ERR_OUT_OF_RANGE: headersTimeout exceeds requestTimeout");
        this.next = new Atomic<uint64>(0);
        this.keepAlive = new Atomic<uint32>(options.keepAliveTimeout ?? 5000);
        this.headers = new Atomic<uint32>(headers);
        this.request = new Atomic<uint32>(request);
        this.timeout = new Atomic<uint32>(0);
        this.fields = new Atomic<uint32>(options.maxHeadersCount ?? 2000);
        this.maximum = new Atomic<uint32>(options.maxRequestsPerSocket ?? 0);
        this.requests = new Listeners<Request>();
        this.continues = new Listeners<Request>();
        this.expectations = new Listeners<Request>();
        this.upgrades = new Listeners<Upgrade>();
        this.tunnels = new Listeners<Upgrade>();
        this.clientErrors = new Listeners<ClientError>();
        this.timeouts = new Listeners<(socket: Duplex) => void>();
        this.errors = copy(errors);
        this.closing = new Atomic<boolean>(false);
        this.peers = new Mutex<Shared<Peer>[]>([]);
    }

    enter(peer: Shared<Peer>): void {
        using guard = this.peers.lock();
        guard.value.add(copy(peer));
    }

    leave(peer: Shared<Peer>): void {
        using guard = this.peers.lock();
        let i: uint32 = 0;
        while (i < guard.value.count) {
            if (guard.value[i].value.id === peer.value.id) {
                guard.value.remove(i);
                return;
            }
            i += 1;
        }
    }

    disconnect(all: boolean): void {
        let active: Shared<Peer>[] = [];
        {
            using guard = this.peers.lock();
            for (const peer of guard.value) {
                if (!peer.value.upgraded.load() && (all || peer.value.idle.load())) active.add(copy(peer));
            }
        }
        for (const peer of active) peer.value.socket.close();
    }
}

function arm(clock: Deadline, milliseconds: uint32, peer: Shared<Peer>): void {
    const owner = peer.weak();
    clock.set(milliseconds, move((): void => {
        const live = owner.upgrade();
        if (live !== null) live.value.socket.close();
    }));
}

function idleTimer(exchange: Exchange, peer: Shared<Peer>, registry: Registry): void {
    const owner = peer.weak();
    const listeners = copy(registry.timeouts);
    exchange.idle.set(registry.timeout.load(), move((): void => {
        const live = owner.upgrade();
        if (live === null) return;
        const snapshot = listeners.snapshot();
        if (snapshot.count === 0) live.value.socket.close();
        for (const entry of snapshot) {
            if (entry.value.id.load() !== 0) entry.value.handler(asDuplex(live.value.socket));
        }
    }));
}

async function receive(
    registry: owned<Shared<Registry>>, peer: owned<Shared<Peer>>, previous: owned<uint8[]>, subsequent: boolean
): Task<Shared<Input> | null> {
    const wire = copy(peer.value.socket.wire().value.connection);
    const state = new Shared<Exchange>(new Exchange(null, copy(wire)));
    let decoder = new Decoder(false, "", registry.value.fields.load());
    const header = new Deadline();
    const keep = new Deadline();
    if (subsequent && previous.count === 0) {
        arm(keep, registry.value.keepAlive.load(), peer);
        const bytes = await wire.read(16384);
        keep.stop();
        if (bytes === null) return null;
        previous = move(bytes);
    }
    arm(header, registry.value.headers.load(), peer);
    arm(state.value.request, registry.value.request.load(), peer);
    idleTimer(state.value, peer, registry.value);
    if (previous.count > 0) decoder.put(move(previous));
    while (true) {
        const head = decoder.head();
        if (head !== null) {
            header.stop();
            peer.value.idle.store(false);
            const format = new Format(head.headers);
            state.value.persistent.store(!format.close && (head.version === "HTTP/1.1" || format.keep));
            const input = new Shared<Input>(new Input(move(state), move(head), move(decoder)));
            input.value.finish();
            return move(input);
        }
        const next = await wire.read(16384);
        if (next === null) return null;
        state.value.idle.touch();
        decoder.put(move(next));
    }
}

type Errors = Listeners<(error: Error) => void>;

async function invoke(
    entry: owned<Shared<Entry<Request>>>, input: owned<Shared<Input>>, output: owned<Shared<Writer>>,
    active: owned<Shared<Atomic<uint32>>>, errors: owned<Errors>
): Task<void> {
    const exchange = copy(input.value.exchange);
    try {
        const request = new IncomingMessage(new IncomingMessageHandle(move(input)));
        const response = new ServerResponse(new ServerResponseHandle(copy(output)));
        await entry.value.handler(move(request), move(response));
    } catch (error) {
        emitError(errors, error);
        if (exchange.value.closed.load()) return;
        if (!output.value.sent()) {
            exchange.value.persistent.store(false);
            output.value.status(500);
            await write(move(output), [], true);
        }
        exchange.value.end(false, false);
    } finally {
        active.value.store(active.value.load() - 1);
        exchange.value.changed.wake();
    }
}

async function dispatch(
    list: owned<Listeners<Request>>, input: owned<Shared<Input>>, output: owned<Shared<Writer>>, errors: owned<Errors>
): Task<void> {
    const active = new Shared<Atomic<uint32>>(new Atomic<uint32>(0));
    const pending = new Deliveries();
    for (const entry of list.snapshot()) {
        if (entry.value.id.load() === 0) continue;
        active.value.store(active.value.load() + 1);
        const task = invoke(copy(entry), copy(input), copy(output), copy(active), copy(errors));
        const failed = copy(errors);
        pending.start(move(task), move((error: Error): void => { emitError(failed, error); }));
    }
    pending.close();
    const exchange = copy(input.value.exchange);
    while (active.value.load() !== 0 && !exchange.value.closed.load() && !exchange.value.ended.load()) {
        await exchange.value.changed.next();
    }
}

function upgrade(
    list: Listeners<Upgrade>, peer: Shared<Peer>, input: Shared<Input>, errors: Errors
): void {
    const data = input.value.rest();
    const socket = asDuplex(peer.value.socket);
    peer.value.upgraded.store(true);
    input.value.exchange.value.end(false, true);
    const pending = new Deliveries();
    for (const entry of list.snapshot()) {
        if (entry.value.id.load() === 0) continue;
        const request = new IncomingMessage(new IncomingMessageHandle(copy(input)));
        try {
            const task = entry.value.handler(move(request), copy(socket), [...data]);
            const failed = copy(errors);
            const owner = copy(peer);
            pending.start(move(task), move((error: Error): void => {
                owner.value.socket.close();
                emitError(failed, error);
            }));
        } catch (error) {
            peer.value.socket.close();
            emitError(errors, error);
        }
    }
    pending.close();
}

async function handle(
    registry: owned<Shared<Registry>>, input: owned<Shared<Input>>, output: owned<Shared<Writer>>, expect: string | null
): Task<void> {
    if (expect !== null) {
        if (expect.lower() === "100-continue") {
            if (registry.value.continues.snapshot().count > 0) {
                await dispatch(copy(registry.value.continues), move(input), move(output), copy(registry.value.errors));
                return;
            }
            inform(output, 100, new Headers());
        } else {
            if (registry.value.expectations.snapshot().count > 0) {
                await dispatch(copy(registry.value.expectations), move(input), move(output), copy(registry.value.errors));
            } else {
                output.value.status(417);
                await write(move(output), [], true);
            }
            return;
        }
    }
    await dispatch(copy(registry.value.requests), move(input), move(output), copy(registry.value.errors));
}

async function serve(
    registry: owned<Shared<Registry>>, peer: owned<Shared<Peer>>, input: owned<Shared<Input>>
): Task<void> {
    const fields = headersOf(input.value.head.headers);
    const method = input.value.head.method;
    if (method === "CONNECT" || fields.has("upgrade")) {
        const list = method === "CONNECT" ? copy(registry.value.tunnels) : copy(registry.value.upgrades);
        upgrade(list, peer, input, registry.value.errors);
        return;
    }
    const exchange = copy(input.value.exchange);
    const output = new Shared<Writer>(new Writer(copy(exchange), method, "", new Headers()));
    try {
        await handle(copy(registry), copy(input), copy(output), fields.get("expect"));
        if (exchange.value.closed.load()) return;
        if (!input.value.done()) {
            const message = new IncomingMessage(new IncomingMessageHandle(copy(input)));
            while (await message.read() !== null) {}
        }
    } catch (error) {
        if (exchange.value.closed.load() && !exchange.value.ended.load()) return;
        emitError(registry.value.errors, error);
        peer.value.socket.close();
    }
}

async function readAhead(input: owned<Shared<Input>>): Task<void> {
    const wire = input.value.exchange.value.wire();
    if (wire === null) return;
    try {
        const ahead = await wire.read(16384);
        if (ahead === null) {
            input.value.exchange.value.end(false, false);
            return;
        }
        using guard = input.value.body.lock();
        guard.value.put(move(ahead));
    } catch (error) {
        input.value.exchange.value.fail(error);
    }
}

async function waitForOutput(input: owned<Shared<Input>>, peer: owned<Shared<Peer>>): Task<void> {
    const exchange = copy(input.value.exchange);
    const wire = peer.value.socket.wire();
    let ahead: Task<void> | null = null;
    if (input.value.reusable()) ahead = readAhead(copy(input));
    while (!exchange.value.closed.load() && !exchange.value.ended.load()) {
        if (wire.value.destroyed.load()) {
            exchange.value.end(false, false);
            return;
        }
        await exchange.value.changed.either(wire.value.changed);
    }
}

async function conversations(registry: owned<Shared<Registry>>, peer: owned<Shared<Peer>>): Task<void> {
    let pending: uint8[] = [];
    let count: uint32 = 0;
    while (!registry.value.closing.load()) {
        peer.value.idle.store(true);
        const input = await receive(copy(registry), copy(peer), move(pending), count > 0);
        if (input === null) return;
        count += 1;
        const limit = registry.value.maximum.load();
        if (limit !== 0 && count >= limit) input.value.exchange.value.persistent.store(false);
        await serve(copy(registry), copy(peer), copy(input));
        if (peer.value.upgraded.load()) return;
        if (!input.value.exchange.value.ended.load()) await waitForOutput(copy(input), copy(peer));
        if (!input.value.exchange.value.persistent.load()) return;
        if (!input.value.done() || !input.value.exchange.value.ended.load()) return;
        pending = input.value.rest();
        if (!input.value.reusable()) return;
    }
}

export async function accept(registry: owned<Shared<Registry>>, socket: owned<SocketHandle>): Task<void> {
    const id = registry.value.next.load();
    registry.value.next.store(id + 1);
    const peer = new Shared<Peer>(new Peer(move(socket), id));
    registry.value.enter(peer);
    try {
        await conversations(copy(registry), copy(peer));
    } catch (error) {
        if (!peer.value.socket.wire().value.connection.closed()) {
            const duplex = asDuplex(peer.value.socket);
            for (const entry of registry.value.clientErrors.snapshot()) {
                if (entry.value.id.load() === 0) continue;
                peer.value.upgraded.store(true);
                entry.value.handler(error, duplex);
            }
        }
    } finally {
        registry.value.leave(peer);
        if (!peer.value.upgraded.load()) peer.value.socket.close();
    }
}
