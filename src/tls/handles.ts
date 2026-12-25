import type { SecureContext } from "../tls";
import { ServerOptions } from "./options";
import { ServerHandle as Listener } from "../net/server";
import { ServerOptions as ListenOptions } from "../net/addresses";
import { NativeContext, TlsOptions } from "../network/context";

export { SocketHandle as TLSSocketHandle } from "../net/socket";
export { NativeContext as SecureContextHandle } from "../network/context";

export class Callbacks {
    readonly request: boolean;
    readonly strict: boolean;
    readonly protocols: string[] | null;
    readonly alpn: ((servername: string, protocols: string[]) => string | null) | null;
    readonly sni: ((servername: string) => SecureContext | null) | null;

    constructor(options: owned<ServerOptions>) {
        this.request = options.requestCert ?? false;
        this.strict = options.rejectUnauthorized ?? true;
        this.protocols = replace(options.alpnProtocols, null);
        this.alpn = replace(options.alpnCallback, null);
        this.sni = replace(options.sniCallback, null);
    }
}

export class ServerHandle {
    readonly server: Listener;
    readonly callbacks: Shared<Callbacks>;

    constructor(callbacks: owned<Shared<Callbacks>>, settings: owned<TlsOptions>) {
        this.server = new Listener(new ListenOptions(), settings);
        this.callbacks = move(callbacks);
    }

    context(): NativeContext {
        const current = this.server.source.value.security();
        if (current === null) throw new Error("ERR_TLS_INVALID_STATE: No context on TLS server");
        return current.context;
    }
}
