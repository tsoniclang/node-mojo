import { EventSubscription } from "../events";
import { Listeners, NativeTurn, dispatch, watchSource, nativeCancel, emitError } from "../events/transport";
import { Decoder, fieldLimit } from "../network/framing";
import { Connection } from "../network/connection";
import { Head } from "../network/headers";
import type { Duplex } from "../stream";
import { Exchange, Input, IncomingMessageHandle, notify, report, headersOf } from "./handles";
import { Headers } from "./headers";
import { IncomingMessage } from "./incoming";
import { Lease } from "./agent";
import { Writer } from "./outgoing";
import { upgraded } from "./upgrade";

type Reply = (response: owned<IncomingMessage>) => Task<void>;
type Upgrade = (response: owned<IncomingMessage>, socket: owned<Duplex>, head: owned<uint8[]>) => Task<void>;
type Information = (statusCode: uint32, headers: owned<Headers>) => void;
type Timeout = () => Task<void>;

export class Request {
    readonly writer: Shared<Writer>;
    readonly result: Mutex<Shared<Input> | null>;
    readonly replies: Listeners<Reply>;
    readonly information: Listeners<Information>;
    readonly upgrades: Listeners<Upgrade>;
    readonly timeouts: Listeners<Timeout>;
    readonly aborted: Listeners<() => void>;

    constructor(writer: owned<Shared<Writer>>) {
        this.writer = move(writer);
        this.result = new Mutex<Shared<Input> | null>(null);
        this.replies = new Listeners<Reply>();
        this.information = new Listeners<Information>();
        this.upgrades = new Listeners<Upgrade>();
        this.timeouts = new Listeners<Timeout>();
        this.aborted = new Listeners<() => void>();
    }

    message(): IncomingMessage | null {
        using guard = this.result.lock();
        if (guard.value === null) return null;
        return new IncomingMessage(new IncomingMessageHandle(copy(guard.value)));
    }

    report(error: Error): void {
        if (this.writer.value.exchange.value.closed.load()) report(this.writer.value.exchange.value.errors, error);
        else this.writer.value.exchange.value.fail(error);
    }

    watch(task: owned<Task<void>>): void {
        const owner = this.writer.value.exchange.weak();
        const errors = this.writer.value.exchange.value.errors.active();
        dispatch(move(task), move((error: Error): void => {
            const live = owner.upgrade();
            if (live === null || live.value.closed.load()) emitError(errors, error);
            else live.value.fail(error);
        }));
    }

    respond(handler: owned<Reply>): origins<EventSubscription, handler> {
        const reply = this.message();
        if (reply !== null) {
            try { this.watch(handler(move(reply))); }
            catch (error) { this.report(error); }
        }
        return this.replies.add(move(handler));
    }

    publish(input: Shared<Input>): void {
        {
            using guard = this.result.lock();
            guard.value = copy(input);
        }
        this.writer.value.exchange.value.changed.wake();
        for (const entry of this.replies.snapshot()) {
            if (entry.value.id.load() === 0) continue;
            try { this.watch(entry.value.handler(new IncomingMessage(new IncomingMessageHandle(copy(input))))); }
            catch (error) { this.report(error); }
        }
        input.value.finish();
    }

    inform(head: Head): void {
        for (const entry of this.information.snapshot()) {
            if (entry.value.id.load() !== 0) entry.value.handler(head.status, headersOf(head.headers));
        }
    }

    switchProtocol(input: Shared<Input>, wire: Connection): void {
        const duplex = upgraded(copy(wire));
        const bytes = input.value.rest();
        for (const entry of this.upgrades.snapshot()) {
            if (entry.value.id.load() === 0) continue;
            try {
                const message = new IncomingMessage(new IncomingMessageHandle(copy(input)));
                this.watch(entry.value.handler(move(message), copy(duplex), [...bytes]));
            } catch (error) { this.report(error); }
        }
        this.writer.value.exchange.value.end(false, true);
    }

    timeout(): void {
        for (const entry of this.timeouts.snapshot()) {
            if (entry.value.id.load() === 0) continue;
            try { this.watch(entry.value.handler()); }
            catch (error) { this.report(error); }
        }
    }

    abort(): void {
        if (this.writer.value.exchange.value.closed.load()) return;
        this.writer.value.exchange.value.reject(new Error("ECONNRESET: The request was aborted"));
        notify(this.aborted);
    }
}

async function receive(owner: owned<Weak<Request>>, exchange: owned<Shared<Exchange>>, method: string): Task<void> {
    let wire = exchange.value.wire();
    while (wire === null) {
        if (exchange.value.closed.load()) return;
        await exchange.value.changed.next();
        wire = exchange.value.wire();
    }
    if (wire === null) return;
    let decoder = new Decoder(true, method, fieldLimit);
    while (true) {
        const head = decoder.head();
        if (head === null) {
            const bytes = await wire.read(16384);
            if (bytes === null) throw new Error("ECONNRESET: socket hang up");
            exchange.value.idle.touch();
            decoder.put(move(bytes));
            continue;
        }
        const request = owner.upgrade();
        if (request === null) return;
        if (head.status < 200 && head.status !== 101) {
            request.value.inform(head);
            continue;
        }
        const upgrade = decoder.upgraded();
        const input = new Shared<Input>(new Input(copy(exchange), move(head), move(decoder)));
        if (upgrade) request.value.switchProtocol(input, wire);
        else request.value.publish(input);
        return;
    }
}

export class ClientRequestHandle {
    readonly writer: Shared<Writer>;
    readonly request: Shared<Request>;
    private readonly reader: NativeTurn;

    constructor(writer: owned<Shared<Writer>>) {
        const request = new Shared<Request>(new Request(copy(writer)));
        const weak = request.weak();
        writer.value.exchange.value.timeout.active().add(move((): void => {
            const active = weak.upgrade();
            if (active !== null) active.value.timeout();
        }));
        const exchange = copy(writer.value.exchange);
        const pending = receive(request.weak(), copy(exchange), writer.value.method);
        this.reader = watchSource(dispatch(move(pending), move((error: Error): void => { exchange.value.fail(error); })));
        this.writer = move(writer);
        this.request = move(request);
    }

    @drop
    release(this: mut<ClientRequestHandle>): void {
        nativeCancel(this.reader);
    }

    lease(): Shared<Lease> {
        if (this.writer.value.exchange.value.lease === null) throw new Error("ERR_INVALID_STATE: Missing client agent");
        return copy(this.writer.value.exchange.value.lease);
    }
}

export async function response(request: owned<Shared<Request>>): Task<IncomingMessage> {
    while (true) {
        const message = request.value.message();
        if (message !== null) return move(message);
        if (request.value.writer.value.exchange.value.closed.load()) {
            throw request.value.writer.value.exchange.value.failureOrClosed();
        }
        await request.value.writer.value.exchange.value.changed.next();
    }
}
