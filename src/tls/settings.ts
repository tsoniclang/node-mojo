import {
    NativeContext, TlsOptions, tlsContext, contextAlpn, contextAlgorithms,
    contextCertificates, contextKey, contextPfx, contextSystem, encodeProtocols
} from "../network/context";
import { ConnectOptions, SecureContextOptions, ServerOptions, validateConnectOptions } from "./options";

type Options = ConnectOptions | SecureContextOptions | ServerOptions;

function version(name: string | null, fallback: int32): int32 {
    if (name === null) return fallback;
    if (name === "TLSv1") return 0x301;
    if (name === "TLSv1.1") return 0x302;
    if (name === "TLSv1.2") return 0x303;
    if (name === "TLSv1.3") return 0x304;
    throw new Error("ERR_INVALID_ARG_VALUE: Unknown protocol version");
}

function methodVersion(name: string): int32 {
    for (const suffix of ["_method", "_server_method", "_client_method"]) {
        if (name === "TLS" + suffix || name === "SSLv23" + suffix) return 0;
        if (name === "TLSv1" + suffix) return 0x301;
        if (name === "TLSv1_1" + suffix) return 0x302;
        if (name === "TLSv1_2" + suffix) return 0x303;
    }
    throw new Error("ERR_TLS_INVALID_PROTOCOL_METHOD: Unknown protocol " + name);
}

function create(options: Options, server: boolean, request: boolean, strict: boolean): NativeContext {
    const method = options.secureProtocol;
    if (method !== null) {
        if (options.minVersion !== null || options.maxVersion !== null) {
            throw new Error("ERR_TLS_PROTOCOL_VERSION_CONFLICT: Protocol method and version both supplied");
        }
        const fixed = methodVersion(method);
        if (fixed !== 0) return tlsContext(server, request, strict, fixed, fixed);
    }
    return tlsContext(server, request, strict, version(options.minVersion, 0x303), version(options.maxVersion, 0x304));
}

function algorithms(options: Options, context: NativeContext): void {
    const names = options.ciphers ?? "";
    let older: string[] = [];
    let suites: string[] = [];
    if (!names.isEmpty) {
        for (const name of names.split(":")) {
            if (name.isEmpty) continue;
            if (name.startsWith("TLS_") || name.startsWith("!TLS_")) suites.add(name);
            else older.add(name);
        }
        if (older.count === 0 && suites.count === 0) {
            throw new Error("ERR_INVALID_ARG_VALUE: Empty list of ciphers");
        }
    }
    contextAlgorithms(context, older.join(":"), suites.join(":"), options.sigalgs ?? "", options.ecdhCurve ?? "");
}

export function prepare(options: Options, server: boolean, request: boolean, strict: boolean): NativeContext {
    const context = create(options, server, request, strict);
    algorithms(options, context);
    if (options.ca !== null) contextCertificates(context, options.ca, true);
    else if (!server || request) contextSystem(context);
    if (options.cert !== null) contextCertificates(context, options.cert, false);
    const passphrase = options.passphrase ?? "";
    if (options.key !== null) contextKey(context, options.key, passphrase);
    if (options.pfx !== null) {
        if (is<string>(options.pfx)) contextPfx(context, options.pfx.toBytes(), passphrase);
        else contextPfx(context, options.pfx, passphrase);
    }
    return context;
}

export function clientOptions(options: ConnectOptions): TlsOptions {
    validateConnectOptions(options);
    const context = prepare(options, false, false, options.rejectUnauthorized ?? true);
    if (options.alpnProtocols !== null) contextAlpn(context, encodeProtocols(options.alpnProtocols));
    const sni = options.servername ?? "";
    const identity = sni.isEmpty ? options.host : sni;
    return new TlsOptions(context, identity, sni, null);
}
