import { SocketHandle } from "../net/socket";
import { ServerHandle as Listener, buildServer } from "../tls/handles";
import { ServerOptions as TlsOptions } from "../tls/options";
import { ServerOptions as Limits } from "../http/options";
import { ServerHandle as HttpServerHandle } from "../http/server";
import { asDuplex } from "../http/upgrade";
import { ServerOptions } from "./options";

function credentials(options: ServerOptions): TlsOptions {
    let tls = new TlsOptions();
    tls.key = options.key;
    tls.cert = options.cert;
    tls.ca = options.ca;
    tls.passphrase = options.passphrase;
    tls.requestCert = options.requestCert;
    tls.rejectUnauthorized = options.rejectUnauthorized;
    tls.minVersion = options.minVersion;
    tls.maxVersion = options.maxVersion;
    tls.ciphers = options.ciphers;
    tls.sigalgs = options.sigalgs;
    tls.ecdhCurve = options.ecdhCurve;
    tls.secureProtocol = options.secureProtocol;
    if (options.pfx !== null) {
        if (is<string>(options.pfx)) tls.pfx = options.pfx;
        else tls.pfx = [...options.pfx];
    }
    return move(tls);
}

export class ServerHandle {
    readonly listener: Listener;
    private readonly limits: Limits;

    constructor(options: owned<ServerOptions>) {
        let tls = credentials(options);
        tls.ticketKeys = replace(options.ticketKeys, null);
        tls.alpnProtocols = replace(options.alpnProtocols, null);
        tls.alpnCallback = replace(options.alpnCallback, null);
        tls.sniCallback = replace(options.sniCallback, null);
        this.listener = buildServer(move(tls));
        let limits = new Limits();
        limits.keepAliveTimeout = options.keepAliveTimeout;
        limits.requestTimeout = options.requestTimeout;
        limits.headersTimeout = options.headersTimeout;
        limits.maxHeadersCount = options.maxHeadersCount;
        limits.maxRequestsPerSocket = options.maxRequestsPerSocket;
        this.limits = move(limits);
    }

    attach(): HttpServerHandle {
        const handle = new HttpServerHandle(this.limits, copy(this.listener.server));
        const listeners = copy(handle.registry.value.clientErrors);
        this.listener.server.source.value.failed.add(move((error: Error, client: SocketHandle): void => {
            for (const entry of listeners.snapshot()) {
                if (entry.value.id.load() !== 0) entry.value.handler(error, asDuplex(client));
            }
        }));
        return move(handle);
    }

    replace(options: ServerOptions): void {
        let tls = credentials(options);
        if (options.ticketKeys !== null) tls.ticketKeys = [...options.ticketKeys];
        this.listener.replace(tls);
    }
}
