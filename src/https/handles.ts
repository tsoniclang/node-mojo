import { hash } from "../crypto";
import { isIP } from "../net/ip";
import { AgentSlot } from "../http/handles";
import { Destination, Manager } from "../http/agent";
import { Message, build } from "../http/client";
import type { ClientRequest } from "../http/client";
import { ConnectOptions } from "../tls/options";
import { clientOptions } from "../tls/settings";
import { AgentOptions, RequestOptions } from "./options";

function field(value: string | null): string {
    if (value === null) return "-";
    return `${value.byteCount}:${value}`;
}

function secret(value: string | null): string {
    return value === null ? "-" : field(hash("sha256", value));
}

function policy(options: ConnectOptions): string {
    let key = (options.rejectUnauthorized ?? true) ? "verified" : "unverified";
    key += field(options.servername) + field(options.secureProtocol);
    key += field(options.minVersion) + field(options.maxVersion);
    key += field(options.ciphers) + field(options.sigalgs) + field(options.ecdhCurve);
    key += secret(options.ca) + secret(options.cert) + secret(options.key) + secret(options.passphrase);
    if (options.pfx === null) key += "-";
    else if (is<string>(options.pfx)) key += "s" + secret(options.pfx);
    else key += "b" + field(hash("sha256", options.pfx));
    if (options.alpnProtocols === null) return key + "-";
    key += "+";
    for (const protocol of options.alpnProtocols) key += field(protocol);
    return key;
}

function apply(target: mut<ConnectOptions>, settings: AgentOptions | RequestOptions | ConnectOptions): void {
    if (settings.servername !== null) target.servername = settings.servername;
    if (settings.ca !== null) target.ca = settings.ca;
    if (settings.cert !== null) target.cert = settings.cert;
    if (settings.key !== null) target.key = settings.key;
    if (settings.passphrase !== null) target.passphrase = settings.passphrase;
    if (settings.ciphers !== null) target.ciphers = settings.ciphers;
    if (settings.sigalgs !== null) target.sigalgs = settings.sigalgs;
    if (settings.ecdhCurve !== null) target.ecdhCurve = settings.ecdhCurve;
    if (settings.rejectUnauthorized !== null) target.rejectUnauthorized = settings.rejectUnauthorized;
    if (settings.pfx !== null) {
        if (is<string>(settings.pfx)) target.pfx = settings.pfx;
        else target.pfx = [...settings.pfx];
    }
}

export function defaults(options: AgentOptions): ConnectOptions {
    let settings = new ConnectOptions("", 0);
    apply(settings, options);
    return move(settings);
}

function destination(options: RequestOptions, defaults: ConnectOptions | null): Destination {
    const host = options.hostname.isEmpty ? "localhost" : options.hostname;
    let tls = new ConnectOptions(host, options.port);
    tls.servername = isIP(host) === 0 ? host : null;
    tls.secureProtocol = options.secureProtocol;
    tls.minVersion = options.minVersion;
    tls.maxVersion = options.maxVersion;
    if (options.alpnProtocols !== null) tls.alpnProtocols = [...options.alpnProtocols];
    apply(tls, options);
    if (defaults !== null) apply(tls, defaults);
    return new Destination(host, uint16(options.port), clientOptions(tls), policy(tls));
}

export function buildRequest(options: RequestOptions, forceGet: boolean): ClientRequest {
    let slot = new AgentSlot(new Shared<Manager>(new Manager(true)));
    if (options.agent !== null) options.agent.select(slot);
    const peer = destination(options, slot.value.value.secure);
    const message = new Message(forceGet ? "GET" : options.method, options.path, options.timeout, options.setHost);
    return build(message, options.headers, copy(slot.value), move(peer));
}
