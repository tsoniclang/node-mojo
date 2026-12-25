import { Listeners, Deliveries, emitError } from "../events/transport";
import { Connection } from "../network/connection";
import { Decoder } from "../network/framing";
import { Header, Head } from "../network/headers";
import { Turns } from "../network/turns";
import { Waiters } from "../streams/wait";
import { StringDecoder } from "../string_decoder";
import { Headers } from "./headers";
import { Manager, Lease } from "./agent";
import { Deadline } from "./deadline";

export class AgentSlot {
    value: Shared<Manager>;
    constructor(value: owned<Shared<Manager>>) { this.value = move(value); }
}

export function notify(list: Listeners<() => void>): void {
    for (const entry of list.snapshot()) {
        if (entry.value.id.load() !== 0) entry.value.handler();
    }
}

export function headersOf(fields: Header[]): Headers {
    let result = new Headers();
    for (const entry of fields) result.append(entry.name, entry.value);
    return move(result);
}

export function premature(): Error {
    return new Error("ERR_STREAM_PREMATURE_CLOSE: Premature close");
}

export class Exchange {
    readonly lease: Shared<Lease> | null;
    readonly connected: Mutex<Connection | null>;
    readonly closed: Atomic<boolean>;
    readonly ended: Atomic<boolean>;
    readonly committed: Atomic<boolean>;
    readonly expired: Shared<Atomic<boolean>>;
    readonly received: Atomic<boolean>;
    readonly persistent: Atomic<boolean>;
    readonly changed: Waiters;
    readonly failure: Mutex<string | null>;
    readonly errors: Listeners<(error: Error) => void>;
    readonly finish: Listeners<() => void>;
    readonly close: Listeners<() => void>;
    readonly timeout: Listeners<() => void>;
    readonly idle: Deadline;
    readonly request: Deadline;
    readonly deliveries: Deliveries;

    constructor(lease: owned<Shared<Lease> | null>, connection: owned<Connection | null>) {
        this.lease = move(lease);
        this.connected = new Mutex<Connection | null>(move(connection));
        this.closed = new Atomic<boolean>(false);
        this.ended = new Atomic<boolean>(false);
        this.committed = new Atomic<boolean>(false);
        this.expired = new Shared<Atomic<boolean>>(new Atomic<boolean>(false));
        this.received = new Atomic<boolean>(false);
        this.persistent = new Atomic<boolean>(true);
        this.changed = new Waiters();
        this.failure = new Mutex<string | null>(null);
        this.errors = new Listeners<(error: Error) => void>();
        this.finish = new Listeners<() => void>();
        this.close = new Listeners<() => void>();
        this.timeout = new Listeners<() => void>();
        this.idle = new Deadline();
        this.request = new Deadline();
        this.deliveries = new Deliveries();
    }

    wire(): Connection | null {
        using guard = this.connected.lock();
        return copy(guard.value);
    }

    attach(wire: Connection): void {
        {
            using guard = this.connected.lock();
            guard.value = copy(wire);
        }
        this.changed.wake();
    }

    failureOrClosed(): Error {
        using guard = this.failure.lock();
        if (guard.value !== null) return new Error(copy(guard.value));
        return premature();
    }

    complete(): void {
        if (this.received.load() && this.ended.load()) this.end(true, false);
    }

    end(success: boolean, upgrade: boolean): void {
        if (this.closed.load()) return;
        this.closed.store(true);
        this.idle.stop();
        this.request.stop();
        if (this.lease !== null) this.lease.value.end(success && this.persistent.load(), upgrade);
        else if (!success && !upgrade) {
            const wire = this.wire();
            if (wire !== null) wire.abort();
        }
        this.changed.wake();
        this.deliveries.close();
        notify(this.close);
    }

    reject(error: Error): void {
        if (this.closed.load()) return;
        {
            using guard = this.failure.lock();
            guard.value = copy(error.message);
        }
        // The server must still be able to send its error response.
        this.end(false, true);
    }

    fail(error: Error): void {
        if (this.closed.load()) return;
        {
            using guard = this.failure.lock();
            if (guard.value !== null) return;
            guard.value = copy(error.message);
        }
        try { emitError(this.errors, error); }
        finally { this.end(false, false); }
    }

}

export async function finished(exchange: owned<Shared<Exchange>>): Task<void> {
    while (!exchange.value.ended.load()) {
        if (exchange.value.closed.load()) throw exchange.value.failureOrClosed();
        await exchange.value.changed.next();
    }
}

export function setIdle(exchange: Shared<Exchange>, delay: uint32): void {
    const owner = exchange.weak();
    exchange.value.idle.set(delay, move((): void => {
        const live = owner.upgrade();
        if (live !== null && !live.value.closed.load()) notify(live.value.timeout);
    }));
}

export class Input {
    readonly exchange: Shared<Exchange>;
    readonly head: Head;
    readonly body: Mutex<Decoder>;
    readonly text: Mutex<StringDecoder>;
    readonly readers: Turns;
    readonly aborted: Listeners<() => void>;
    readonly closed: Listeners<() => void>;
    readonly errors: Listeners<(error: Error) => void>;

    constructor(exchange: owned<Shared<Exchange>>, head: owned<Head>, body: owned<Decoder>) {
        this.exchange = move(exchange);
        this.head = move(head);
        this.body = new Mutex<Decoder>(move(body));
        this.text = new Mutex<StringDecoder>(new StringDecoder());
        this.readers = new Turns();
        this.aborted = new Listeners<() => void>();
        this.closed = new Listeners<() => void>();
        this.errors = new Listeners<(error: Error) => void>();
    }

    rest(): uint8[] {
        using guard = this.body.lock();
        return guard.value.rest();
    }

    buffered(): boolean {
        using guard = this.body.lock();
        return guard.value.buffered();
    }

    reusable(): boolean {
        using guard = this.body.lock();
        return guard.value.reusable();
    }

    done(): boolean {
        using guard = this.body.lock();
        return guard.value.done();
    }

    finish(): void {
        if (this.exchange.value.received.load() || !this.done()) return;
        this.exchange.value.received.store(true);
        this.exchange.value.request.stop();
        if (this.exchange.value.lease !== null && !this.reusable()) this.exchange.value.persistent.store(false);
        this.exchange.value.changed.wake();
        this.exchange.value.complete();
        notify(this.closed);
    }

    abort(): void {
        if (this.done() || this.exchange.value.closed.load()) return;
        this.exchange.value.end(false, false);
        notify(this.aborted);
        notify(this.closed);
    }
}

export class IncomingMessageHandle implements Copyable {
    readonly input: Shared<Input>;
    constructor(input: owned<Shared<Input>>) { this.input = move(input); }
}
