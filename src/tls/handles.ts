import { ServerOptions, validateServerOptions } from "./options";
import { ServerHandle as Listener } from "../net/server";
import { ServerOptions as ListenOptions } from "../net/addresses";
import { prepare } from "./settings";
import {
    NativeContext, NativeContext as SecureContextHandle, TlsOptions, Selector, Selection, contextAlpn,
    encodeProtocols, setContextTickets
} from "../network/context";

export declare class SecureContext implements ImplicitlyCopyable {
    constructor(handle: owned<SecureContextHandle>);
}

declare function prepared(context: SecureContext): NativeContext;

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

    replace(options: ServerOptions): void {
        const settings: borrow<Callbacks> = this.callbacks.value;
        const context = serverContext(options, settings.request, settings.strict);
        this.server.replaceTls(serverOptions(context, this.callbacks));
    }

    context(): NativeContext {
        const current = this.server.source.value.security();
        if (current === null) throw new Error("ERR_TLS_INVALID_STATE: No context on TLS server");
        return current.context;
    }
}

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

export function buildServer(options: owned<ServerOptions>): ServerHandle {
    if (options.alpnProtocols !== null && options.alpnCallback !== null) {
        throw new Error("ERR_TLS_ALPN_CALLBACK_WITH_PROTOCOLS: Do not supply both ALPN settings");
    }
    const context = serverContext(options, options.requestCert ?? false, options.rejectUnauthorized ?? true);
    const callbacks = new Shared<Callbacks>(new Callbacks(move(options)));
    const settings = serverOptions(context, callbacks);
    return new ServerHandle(move(callbacks), move(settings));
}
