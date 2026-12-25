import { literal } from "./address";
import { NativeContext, Selection, TlsOptions, decodeProtocols, encodeProtocols } from "./context";
import { NativeSocket, readFrom, writeNow, writeTo } from "./socket";
import { Turns, interruptible } from "./turns";
import { Waiters } from "../streams/wait";

export { TlsOptions } from "./context";

export declare class NativeSession implements ImplicitlyCopyable {
    private constructor();
}

declare function tlsSession(context: NativeContext, pause: boolean): NativeSession;
declare function tlsName(session: NativeSession, identity: owned<string>, numeric: boolean, sni: string): void;
declare function tlsHandshake(session: NativeSession): boolean;
declare function tlsStatus(session: NativeSession): int32;
declare function tlsOfferedName(session: NativeSession): string;
declare function tlsOfferedProtocols(session: NativeSession): uint8[];
declare function tlsSelect(
    session: NativeSession, context: NativeContext, protocols: owned<uint8[]>, required: boolean
): void;
declare function tlsReject(session: NativeSession): void;
declare function tlsRead(session: NativeSession, size: uint32): uint8[] | null;
declare function tlsWrite(session: NativeSession, data: Slice<uint8>, offset: uint32): uint32;
declare function tlsTake(session: NativeSession): uint8[];
declare function tlsFeed(session: NativeSession, bytes: Slice<uint8>): void;
declare function tlsShutdown(session: NativeSession): boolean;
export declare function tlsIdle(session: NativeSession): boolean;
export declare function tlsAuthorized(session: NativeSession): boolean;
export declare function tlsAuthorizationError(session: NativeSession): string;
export declare function tlsAlpn(session: NativeSession): string;

export class Secure {
    readonly socket: NativeSocket;
    readonly session: NativeSession;
    readonly reading: Turns;
    readonly writing: Turns;
    readonly retired: Shared<Atomic<boolean>>;
    readonly generation: Atomic<uint64>;

    constructor(socket: NativeSocket, session: NativeSession, retired: Shared<Atomic<boolean>>) {
        this.retired = copy(retired);
        this.socket = socket;
        this.session = session;
        this.reading = new Turns();
        this.writing = new Turns();
        this.generation = new Atomic<uint64>(0);
    }
}

export function startSecure(socket: NativeSocket, options: TlsOptions, retired: Shared<Atomic<boolean>>): Shared<Secure> {
    const session = tlsSession(options.context, options.selector !== null);
    if (!options.identity.isEmpty) tlsName(session, options.identity, literal(options.identity, 0) !== null, options.sni);
    return new Shared<Secure>(new Secure(socket, session, retired));
}

async function flush(secure: owned<Shared<Secure>>): Task<void> {
    const data = tlsTake(secure.value.session);
    if (data.count === 0 || secure.value.retired.value.load()) return;
    const ticket = secure.value.writing.join();
    let sent = false;
    try {
        const pending = secure.value.writing.wait(ticket);
        if (pending !== null) await move(pending);
        if (!secure.value.retired.value.load()) await writeTo(secure.value.socket, move(data));
        sent = true;
    } finally {
        if (!sent) secure.value.retired.value.store(true);
        secure.value.writing.leave(ticket);
    }
}

async function obtain(secure: owned<Shared<Secure>>, generation: uint64): Task<void> {
    const ticket = secure.value.reading.join();
    try {
        const pending = secure.value.reading.wait(ticket);
        if (pending !== null) await move(pending);
        if (secure.value.generation.load() !== generation) return;
        const bytes = await readFrom(secure.value.socket, 16384);
        if (bytes === null) tlsFeed(secure.value.session, []);
        else tlsFeed(secure.value.session, bytes);
        secure.value.generation.store(generation + 1);
    } finally {
        secure.value.reading.leave(ticket);
    }
}

async function progress(secure: owned<Shared<Secure>>, status: int32): Task<void> {
    const generation = secure.value.generation.load();
    await flush(copy(secure));
    if (status === 2) await obtain(copy(secure), generation);
}

async function choose(
    secure: owned<Shared<Secure>>, options: owned<TlsOptions>, abort: owned<Waiters>, closed: owned<Shared<Atomic<boolean>>>
): Task<void> {
    const session = secure.value.session;
    const selector = copy(options.selector);
    if (selector === null) throw new Error("ERR_TLS_INVALID_STATE: Missing TLS selector");
    const offered = decodeProtocols(tlsOfferedProtocols(session));
    const answer = selector.value.select(tlsOfferedName(session), offered);
    const chosen = await interruptible<Selection>(move(answer), copy(abort), copy(closed));
    const protocol = chosen.protocol;
    if (protocol === null) tlsSelect(session, chosen.context, [], false);
    else tlsSelect(session, chosen.context, encodeProtocols([protocol]), true);
}

export async function establish(
    secure: owned<Shared<Secure>>, options: owned<TlsOptions>, abort: owned<Waiters>, closed: owned<Shared<Atomic<boolean>>>
): Task<void> {
    try {
        while (!tlsHandshake(secure.value.session)) {
            const status = tlsStatus(secure.value.session);
            if (status === 11) {
                try {
                    await choose(copy(secure), copy(options), copy(abort), copy(closed));
                } catch (error) {
                    tlsReject(secure.value.session);
                    try { tlsHandshake(secure.value.session); } catch {}
                    throw move(error);
                }
            } else {
                await progress(copy(secure), status);
            }
        }
        await flush(copy(secure));
    } catch (error) {
        try { await flush(copy(secure)); } catch {}
        throw move(error);
    }
}

export async function readSecure(secure: owned<Shared<Secure>>, count: uint32): Task<uint8[] | null> {
    while (true) {
        const data = tlsRead(secure.value.session, count);
        if (data !== null) {
            await flush(copy(secure));
            if (data.count === 0) return null;
            return move(data);
        }
        await progress(copy(secure), tlsStatus(secure.value.session));
    }
}

export async function writeSecure(secure: owned<Shared<Secure>>, data: owned<uint8[]>): Task<void> {
    let offset: uint32 = 0;
    while (offset < data.count) {
        const count = tlsWrite(secure.value.session, data, offset);
        offset += count;
        await progress(copy(secure), tlsStatus(secure.value.session));
    }
}

export function notify(secure: Shared<Secure>): void {
    tlsShutdown(secure.value.session);
    const data = tlsTake(secure.value.session);
    writeNow(secure.value.socket, data, 0);
}

export async function closeSecure(secure: owned<Shared<Secure>>): Task<boolean> {
    const complete = tlsShutdown(secure.value.session);
    await flush(copy(secure));
    return complete;
}
