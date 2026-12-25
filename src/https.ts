import { ClientRequest, IncomingMessage, ServerResponse, Server as HttpServer } from "./http";
import { endpoint, startGetEnd } from "./http/client";
import { ServerHandle } from "./https/server";
import { buildRequest, defaults } from "./https/handles";
import { contextTickets, setContextTickets } from "./network/context";
import { TLSSocket } from "./tls";
import { SocketHandle } from "./net/socket";
import { AddressInfo } from "./net";
import type { Duplex } from "./stream";
import { EventSubscription } from "./events";
import { AgentOptions, RequestOptions, ServerOptions } from "./https/options";
import { Manager } from "./http/agent";
import { AgentSlot } from "./http/handles";
import { destroy } from "./http/pool";
import { METHODS as httpMethods, STATUS_CODES as httpStatusCodes, AgentOptions as HttpOptions } from "./http";

export { AgentOptions, ServerOptions, RequestOptions } from "./https/options";

export class Agent implements Copyable {
    private readonly pool: Shared<Manager>;

    constructor() { this.pool = createPool(new AgentOptions()); }
    constructor(options: AgentOptions) { this.pool = createPool(options); }
    constructor(slot: AgentSlot) { this.pool = copy(slot.value); }
    select(slot: mut<AgentSlot>): void { slot.value = copy(this.pool); }
    destroy(): void { destroy(this.pool.value.native); }
}

function createPool(options: AgentOptions): Shared<Manager> {
    let plain = new HttpOptions();
    plain.keepAlive = options.keepAlive;
    plain.keepAliveMsecs = options.keepAliveMsecs;
    plain.maxSockets = options.maxSockets;
    plain.maxTotalSockets = options.maxTotalSockets;
    plain.maxFreeSockets = options.maxFreeSockets;
    plain.timeout = options.timeout;
    plain.scheduling = options.scheduling;
    return new Shared<Manager>(new Manager(plain, defaults(options)));
}

export function globalAgent(): Agent { return new Agent(new AgentSlot(new Shared<Manager>(new Manager(true)))); }
export function METHODS(): string[] { return httpMethods(); }
export function STATUS_CODES(): Map<uint32, string> { return httpStatusCodes(); }

export class Server {
    private readonly handle: ServerHandle;
    private readonly delegate: HttpServer;

    constructor(handle: owned<ServerHandle>) {
        this.handle = move(handle);
        this.delegate = new HttpServer(this.handle.attach());
    }

    listen(port: uint32, host: string): Task<AddressInfo> { return this.delegate.listen(port, host); }
    listen(port: uint32): Task<AddressInfo> { return this.delegate.listen(port); }
    address(): AddressInfo | null { return this.delegate.address(); }
    close(): Task<void> { return this.delegate.close(); }
    closed(): Task<void> { return this.delegate.closed(); }

    async getConnections(): Task<uint32> {
        return this.handle.listener.server.source.value.clients.value.count.load();
    }

    closeIdleConnections(): void { this.delegate.closeIdleConnections(); }
    closeAllConnections(): void { this.delegate.closeAllConnections(); }
    setSecureContext(options: ServerOptions): void { this.handle.replace(options); }
    setTicketKeys(keys: Slice<uint8>): void { setContextTickets(this.handle.listener.context(), keys); }
    getTicketKeys(): uint8[] { return contextTickets(this.handle.listener.context()); }

    keepAliveTimeout(): uint32 { return this.delegate.keepAliveTimeout(); }
    setKeepAliveTimeout(milliseconds: uint32): void { this.delegate.setKeepAliveTimeout(milliseconds); }
    headersTimeout(): uint32 { return this.delegate.headersTimeout(); }
    setHeadersTimeout(milliseconds: uint32): void { this.delegate.setHeadersTimeout(milliseconds); }
    requestTimeout(): uint32 { return this.delegate.requestTimeout(); }
    setRequestTimeout(milliseconds: uint32): void { this.delegate.setRequestTimeout(milliseconds); }
    timeout(): uint32 { return this.delegate.timeout(); }
    setTimeout(milliseconds: uint32): void { this.delegate.setTimeout(milliseconds); }
    maxHeadersCount(): uint32 { return this.delegate.maxHeadersCount(); }
    setMaxHeadersCount(count: uint32): void { this.delegate.setMaxHeadersCount(count); }
    maxRequestsPerSocket(): uint32 { return this.delegate.maxRequestsPerSocket(); }
    setMaxRequestsPerSocket(count: uint32): void { this.delegate.setMaxRequestsPerSocket(count); }

    onRequest(handler: owned<(request: owned<IncomingMessage>, response: owned<ServerResponse>) => Task<void>>): origins<EventSubscription, handler> {
        return this.delegate.onRequest(move(handler));
    }

    onCheckContinue(handler: owned<(request: owned<IncomingMessage>, response: owned<ServerResponse>) => Task<void>>): origins<EventSubscription, handler> {
        return this.delegate.onCheckContinue(move(handler));
    }

    onCheckExpectation(handler: owned<(request: owned<IncomingMessage>, response: owned<ServerResponse>) => Task<void>>): origins<EventSubscription, handler> {
        return this.delegate.onCheckExpectation(move(handler));
    }

    onSecureConnection(handler: owned<(socket: owned<TLSSocket>) => Task<void>>): origins<EventSubscription, handler> {
        return this.handle.listener.server.source.value.connections.add(move((client: owned<SocketHandle>): Task<void> => {
            return handler(new TLSSocket(move(client)));
        }));
    }

    onUpgrade(handler: owned<(request: owned<IncomingMessage>, socket: owned<Duplex>, head: owned<uint8[]>) => Task<void>>): origins<EventSubscription, handler> {
        return this.delegate.onUpgrade(move(handler));
    }

    onConnect(handler: owned<(request: owned<IncomingMessage>, socket: owned<Duplex>, head: owned<uint8[]>) => Task<void>>): origins<EventSubscription, handler> {
        return this.delegate.onConnect(move(handler));
    }

    onClientError(handler: owned<(error: Error, socket: Duplex) => void>): origins<EventSubscription, handler> {
        return this.delegate.onClientError(move(handler));
    }

    onError(handler: owned<(error: Error) => void>): origins<EventSubscription, handler> {
        return this.delegate.onError(move(handler));
    }

    onListening(handler: owned<() => void>): origins<EventSubscription, handler> {
        return this.delegate.onListening(move(handler));
    }

    onTimeout(handler: owned<(socket: Duplex) => void>): origins<EventSubscription, handler> {
        return this.delegate.onTimeout(move(handler));
    }

    onClose(handler: owned<() => void>): origins<EventSubscription, handler> {
        return this.delegate.onClose(move(handler));
    }
}

function buildServer(options: owned<ServerOptions>): Server {
    return new Server(new ServerHandle(move(options)));
}

export function createServer(
    options: owned<ServerOptions>,
    requestListener: owned<(request: owned<IncomingMessage>, response: owned<ServerResponse>) => Task<void>>
): Server {
    const server = buildServer(move(options));
    server.onRequest(move(requestListener));
    return move(server);
}
export function createServer(options: owned<ServerOptions>): Server {
    return buildServer(move(options));
}

function buildUrlRequest(url: string, method: string | null): ClientRequest {
    const location = endpoint(url, true);
    let options = new RequestOptions(location.hostname, uint32(location.port));
    options.path = location.target;
    return buildRequest(options, (method ?? "") === "GET");
}

export function request(
    options: RequestOptions,
    callback: owned<(response: owned<IncomingMessage>) => Task<void>>
): ClientRequest {
    const client = buildRequest(options, false);
    client.onResponse(move(callback));
    return move(client);
}
export function request(options: RequestOptions): ClientRequest {
    return buildRequest(options, false);
}
export function request(
    url: string,
    callback: owned<(response: owned<IncomingMessage>) => Task<void>>
): ClientRequest {
    const client = buildUrlRequest(url, null);
    client.onResponse(move(callback));
    return move(client);
}
export function request(url: string): ClientRequest {
    return buildUrlRequest(url, null);
}

export function get(
    options: RequestOptions,
    callback: owned<(response: owned<IncomingMessage>) => Task<void>>
): ClientRequest {
    const client = buildRequest(options, true);
    client.onResponse(move(callback));
    startGetEnd(client);
    return move(client);
}
export function get(options: RequestOptions): ClientRequest {
    const client = buildRequest(options, true);
    startGetEnd(client);
    return move(client);
}
export function get(
    url: string,
    callback: owned<(response: owned<IncomingMessage>) => Task<void>>
): ClientRequest {
    const client = buildUrlRequest(url, "GET");
    client.onResponse(move(callback));
    startGetEnd(client);
    return move(client);
}
export function get(url: string): ClientRequest {
    const client = buildUrlRequest(url, "GET");
    startGetEnd(client);
    return move(client);
}
