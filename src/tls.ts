import type { ReadableSource, WritableSink, StreamStage, StreamCompletion } from "./stream/contracts";
import { EventSubscription } from "./events";
import { AddressInfo, ConnectOptions as Transport } from "./net/addresses";
import { isIP } from "./net/ip";
import { socketValues } from "./net/socket";
import {
    NativeContext, TlsOptions, Selector, Selection, contextAlpn, encodeProtocols,
    contextTickets, setContextTickets
} from "./network/context";
import { NativeSession, tlsAuthorized, tlsAlpn } from "./network/tls";
import { Callbacks, SecureContextHandle, ServerHandle, TLSSocketHandle } from "./tls/handles";
import {
    ConnectOptions, PeerCertificate, SecureContextOptions, ServerOptions,
    validateSecureContextOptions, validateServerOptions
} from "./tls/options";
import { clientOptions, prepare } from "./tls/settings";
import { checkIdentity } from "./tls/identity";

export { ConnectOptions, PeerCertificate, SecureContextOptions, ServerOptions } from "./tls/options";

export declare class SecureContext implements ImplicitlyCopyable {
    constructor(handle: owned<SecureContextHandle>);
}

declare function prepared(context: SecureContext): NativeContext;
declare function peerCertificate(session: NativeSession): string[] | null;
declare function cipherName(session: NativeSession): string | null;
declare function protocol(session: NativeSession): string | null;
declare function servername(session: NativeSession): string | null;
declare function nativeCiphers(): string[];

class Choose implements Selector {
    readonly fallback: NativeContext;
    readonly callbacks: Shared<Callbacks>;

    constructor(fallback: NativeContext, callbacks: Shared<Callbacks>) {
        this.fallback = fallback;
        this.callbacks = copy(callbacks);
    }

    async select(name: string, offered: string[]): Task<Selection> {
        let context = this.fallback;
        const options: borrow<Callbacks> = this.callbacks.value;
        if (options.sni !== null && !name.isEmpty) {
            const chosen = options.sni(name);
            if (chosen !== null) context = prepared(chosen);
        }
        let selected: string | null = null;
        if (options.alpn !== null && offered.count > 0) {
            selected = options.alpn(name, offered);
            if (selected === null) throw new Error("ERR_TLS_ALPN_CALLBACK_INVALID_RESULT: No selected protocol");
        }
        return new Selection(context, selected);
    }
}

function serverContext(options: ServerOptions, request: boolean, strict: boolean): NativeContext {
    validateServerOptions(options);
    const context = prepare(options, true, request, strict);
    if (options.ticketKeys !== null) setContextTickets(context, options.ticketKeys);
    return context;
}

function serverOptions(context: NativeContext, callbacks: Shared<Callbacks>): TlsOptions {
    const settings: borrow<Callbacks> = callbacks.value;
    if (settings.protocols !== null) contextAlpn(context, encodeProtocols(settings.protocols));
    if (settings.sni === null && settings.alpn === null) return new TlsOptions(context, "", "", null);
    const selector = new Shared<Selector>(new Choose(context, callbacks));
    return new TlsOptions(context, "", "", selector);
}

export class Server {
    private readonly handle: ServerHandle;

    constructor(handle: owned<ServerHandle>) {
        this.handle = move(handle);
    }

    listen(port: uint32, host: string): Task<AddressInfo> { return this.handle.server.listen(port, host); }
    listen(port: uint32): Task<AddressInfo> { return this.handle.server.listen(port, ""); }
    address(): AddressInfo | null { return this.handle.server.address(); }
    close(): Task<void> { return this.handle.server.close(); }
    async getConnections(): Task<uint32> { return this.handle.server.source.value.clients.value.count.load(); }

    setSecureContext(options: ServerOptions): void {
        const settings: borrow<Callbacks> = this.handle.callbacks.value;
        const context = serverContext(options, settings.request, settings.strict);
        this.handle.server.replaceTls(serverOptions(context, this.handle.callbacks));
    }

    setTicketKeys(keys: Slice<uint8>): void { setContextTickets(this.handle.context(), keys); }
    getTicketKeys(): uint8[] { return contextTickets(this.handle.context()); }

    onSecureConnection(handler: owned<(socket: owned<TLSSocket>) => Task<void>>): origins<EventSubscription, handler> {
        return this.handle.server.source.value.connections.add(move((client: owned<TLSSocketHandle>): Task<void> => {
            return handler(new TLSSocket(move(client)));
        }));
    }

    onListening(handler: owned<() => void>): origins<EventSubscription, handler> {
        return this.handle.server.source.value.listening.add(move(handler));
    }

    onError(handler: owned<(error: Error) => void>): origins<EventSubscription, handler> {
        return this.handle.server.source.value.errors.add(move(handler));
    }

    onClose(handler: owned<() => void>): origins<EventSubscription, handler> {
        return this.handle.server.source.value.closed.add(move(handler));
    }
}

export class TLSSocket implements ReadableSource, WritableSink, StreamStage, StreamCompletion {
    private readonly handle: TLSSocketHandle;

    constructor(handle: owned<TLSSocketHandle>) {
        this.handle = move(handle);
    }

    private session(): NativeSession | null { return this.handle.wire().value.connection.session(); }

    authorized(): boolean | null {
        const session = this.session();
        return session === null ? null : tlsAuthorized(session);
    }

    getProtocol(): string | null {
        const session = this.session();
        return session === null ? null : protocol(session);
    }

    getCipherName(): string | null {
        const session = this.session();
        return session === null ? null : cipherName(session);
    }

    getAlpnProtocol(): string | null {
        const session = this.session();
        if (session === null) return null;
        const negotiated = tlsAlpn(session);
        return negotiated.isEmpty ? null : negotiated;
    }

    getPeerCertificate(): PeerCertificate | null {
        const session = this.session();
        if (session === null) return null;
        const peer = peerCertificate(session);
        if (peer === null) return null;
        return new PeerCertificate(peer[0], peer[1], peer[2], peer[3], peer[4], peer[5]);
    }

    getServername(): string | null {
        const session = this.session();
        return session === null ? null : servername(session);
    }

    read(): Task<uint8[] | null> { return this.handle.read(); }
    readText(): Task<string | null> { return this.handle.readText(); }
    write(data: owned<uint8[]>): Task<void> { return this.handle.send(move(data), false); }
    write(data: string): Task<void> { return this.handle.send(data.toBytes(), false); }
    end(): Task<void> { return this.handle.send(null, true); }
    end(data: string): Task<void> { return this.handle.send(data.toBytes(), true); }
    end(data: owned<uint8[]>): Task<void> { return this.handle.send(move(data), true); }
    close(): void { this.handle.close(); }

    pause(): void { this.handle.wire().value.pause(true); }
    resume(): void { this.handle.wire().value.pause(false); }
    setNoDelay(noDelay: boolean): void { this.handle.noDelay(noDelay); }
    setKeepAlive(enable: boolean, initialDelay: uint32): void { this.handle.keepAlive(enable, initialDelay); }
    setTimeout(milliseconds: uint32): void { this.handle.timeout(milliseconds); }
    isConnected(): boolean { return this.handle.wire().value.online.load(); }
    isDestroyed(): boolean { return this.handle.wire().value.destroyed.load(); }
    remoteAddress(): AddressInfo | null { return this.handle.wire().value.address(true); }
    localAddress(): AddressInfo | null { return this.handle.wire().value.address(false); }
    bytesRead(): int64 { return int64(this.handle.wire().value.connection.bytesRead()); }
    bytesWritten(): int64 { return int64(this.handle.wire().value.connection.bytesWritten()); }

    onTimeout(handler: owned<() => Task<void>>): origins<EventSubscription, handler> {
        return this.handle.endpoint.value.timeout.add(move(handler));
    }

    onDrain(handler: owned<() => Task<void>>): origins<EventSubscription, handler> {
        return this.handle.endpoint.value.drain.add(move(handler));
    }

    onError(handler: owned<(error: Error) => void>): origins<EventSubscription, handler> {
        return this.handle.endpoint.value.errors.add(move(handler));
    }

    onClose(handler: owned<(hadError: boolean) => void>): origins<EventSubscription, handler> {
        return this.handle.endpoint.value.closed.add(move(handler));
    }

    values(): AsyncSequence<uint8[]> { return socketValues(copy(this.handle)); }
    finished(): Task<void> { return this.handle.finished(); }
}

export function createServer(
    options: owned<ServerOptions>, secureConnectionListener: owned<(socket: owned<TLSSocket>) => Task<void>>
): Server {
    const server = createServer(move(options));
    server.onSecureConnection(move(secureConnectionListener));
    return move(server);
}

export function createServer(options: owned<ServerOptions>): Server {
    if (options.alpnProtocols !== null && options.alpnCallback !== null) {
        throw new Error("ERR_TLS_ALPN_CALLBACK_WITH_PROTOCOLS: Do not supply both ALPN settings");
    }
    const context = serverContext(options, options.requestCert ?? false, options.rejectUnauthorized ?? true);
    const callbacks = new Shared<Callbacks>(new Callbacks(move(options)));
    const settings = serverOptions(context, callbacks);
    return new Server(new ServerHandle(move(callbacks), move(settings)));
}

export async function connect(options: ConnectOptions): Task<TLSSocket> {
    const settings = clientOptions(options);
    const address = new Transport(options.host, options.port);
    const handle = new TLSSocketHandle();
    await handle.connect(address, settings, false);
    return new TLSSocket(move(handle));
}

export async function connect(port: uint32, host: string): Task<TLSSocket> {
    let options = new ConnectOptions(host, port);
    options.servername = isIP(host) === 0 ? host : null;
    return await connect(options);
}

export function createSecureContext(options: SecureContextOptions): SecureContext {
    validateSecureContextOptions(options);
    return new SecureContext(prepare(options, true, false, true));
}

export function getCiphers(): string[] { return nativeCiphers(); }
export function DEFAULT_MIN_VERSION(): string { return "TLSv1.2"; }
export function DEFAULT_MAX_VERSION(): string { return "TLSv1.3"; }

export function checkServerIdentity(hostname: string, certificate: PeerCertificate): Error | null {
    return checkIdentity(hostname, certificate);
}
