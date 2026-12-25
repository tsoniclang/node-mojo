import { hexValue } from "../text/hex";
import { addUtf8 } from "../text/utf8";
import { addressText, literal } from "../network/address";
import { PeerCertificate } from "./options";

function name(text: string): string {
    const value = text.lower();
    if (!value.endsWith(".")) return value;
    return value.slice(value.start, value.end.previous() ?? value.start);
}

function match(host: string, entry: string): boolean {
    const pattern = name(entry);
    for (const byte of pattern.toBytes()) if (byte < 33 || byte > 127) return false;
    if (!pattern.contains("*")) return host === pattern;
    const labels = pattern.split(".");
    const parts = host.split(".");
    if (labels.count !== parts.count || labels.count < 3) return false;
    for (let i: uint32 = 1; i < labels.count; i += 1) if (labels[i] !== parts[i]) return false;
    if (labels[0].contains("xn--")) return parts[0] === labels[0];
    const sides = labels[0].split("*");
    return sides.count === 2 && !parts[0].isEmpty && sides[0].byteCount + sides[1].byteCount <= parts[0].byteCount &&
        parts[0].startsWith(sides[0]) && parts[0].endsWith(sides[1]);
}

function malformed(): Error {
    return new Error("ERR_TLS_CERT_ALTNAME_FORMAT: Invalid quoted subject alternative name");
}

// A subject record contains text attributes or lists of text attributes.
// Quoted alternative names use the same escapes.
class Fields {
    readonly bytes: uint8[];
    at: uint32;

    constructor(text: string) {
        this.bytes = text.toBytes();
        this.at = 0;
    }

    more(): boolean { return this.at < this.bytes.count; }

    take(this: mut<Fields>, c: uint8): boolean {
        if (!this.more() || this.bytes[this.at] !== c) return false;
        this.at += 1;
        return true;
    }

    space(this: mut<Fields>): void {
        while (this.take(32) || this.take(9) || this.take(10) || this.take(13)) {}
    }

    next(this: mut<Fields>): uint8 {
        if (!this.more()) throw malformed();
        const byte = this.bytes[this.at];
        this.at += 1;
        return byte;
    }

    scalar(this: mut<Fields>): uint32 {
        let value: uint32 = 0;
        for (let i: uint32 = 0; i < 4; i += 1) {
            const digit = hexValue(uint32(this.next()));
            if (digit < 0) throw malformed();
            value = value * 16 + uint32(digit);
        }
        return value;
    }

    escape(this: mut<Fields>): uint32 {
        const c = this.next();
        if (c === 34 || c === 47 || c === 92) return uint32(c);
        if (c === 98) return 8;
        if (c === 102) return 12;
        if (c === 110) return 10;
        if (c === 114) return 13;
        if (c === 116) return 9;
        if (c !== 117) throw malformed();
        const high = this.scalar();
        if (high < 0xD800 || high > 0xDFFF) return high;
        if (high > 0xDBFF || !this.take(92) || !this.take(117)) throw malformed();
        const low = this.scalar();
        if (low < 0xDC00 || low > 0xDFFF) throw malformed();
        return (high - 0xD800) * 1024 + low - 0xDC00 + 0x10000;
    }

    quoted(this: mut<Fields>, out: mut<uint8[]>): void {
        while (!this.take(34)) {
            const c = this.next();
            if (c < 32) throw malformed();
            if (c === 92) addUtf8(out, this.escape());
            else out.add(c);
        }
    }

    text(this: mut<Fields>): string {
        this.space();
        if (!this.take(34)) throw malformed();
        let bytes: uint8[] = [];
        this.quoted(bytes);
        this.space();
        return string.fromBytes(bytes) ?? "";
    }

    names(this: mut<Fields>): string[] {
        let names: string[] = [];
        if (!this.take(123)) throw malformed();
        this.space();
        if (this.take(125)) return move(names);
        while (true) {
            const key = this.text();
            if (!this.take(58)) throw malformed();
            this.space();
            if (key === "CN") names = [];
            if (this.take(91)) {
                this.space();
                if (!this.take(93)) {
                    while (true) {
                        const value = this.text();
                        if (key === "CN") names.add(value);
                        if (this.take(93)) break;
                        if (!this.take(44)) throw malformed();
                    }
                }
            } else {
                const value = this.text();
                if (key === "CN") names.add(value);
            }
            this.space();
            if (this.take(125)) break;
            if (!this.take(44)) throw malformed();
        }
        this.space();
        if (this.more()) throw malformed();
        return move(names);
    }

    alternative(this: mut<Fields>): string {
        let bytes: uint8[] = [];
        while (this.more()) {
            const byte = this.next();
            if (byte === 44 && this.take(32)) break;
            if (byte === 34) this.quoted(bytes);
            else bytes.add(byte);
        }
        return string.fromBytes(bytes) ?? "";
    }
}

function common(host: string, subject: string): boolean {
    if (subject.startsWith("{")) {
        let fields = new Fields(subject);
        try {
            for (const value of fields.names()) if (match(host, value)) return true;
            return false;
        } catch { return false; }
    }
    if (!subject.startsWith("CN=")) return match(host, subject);
    const end = subject.start.after("CN=") ?? subject.end;
    return match(host, subject.slice(end).split("\n")[0].split(", ")[0]);
}

export function checkIdentity(hostname: string, certificate: PeerCertificate): Error | null {
    const host = name(hostname);
    const address = literal(host, 0);
    let dns = false;
    let matched = false;
    let fields = new Fields(certificate.subjectAltName);
    try {
        while (fields.more()) {
            const item = fields.alternative();
            if (item.startsWith("DNS:")) {
                dns = true;
                if (address === null && match(host, item.slice(item.start.after("DNS:") ?? item.end))) matched = true;
            } else if (address !== null && item.startsWith("IP Address:")) {
                const candidate = literal(item.slice(item.start.after("IP Address:") ?? item.end), 0);
                if (candidate !== null && addressText(address) === addressText(candidate)) matched = true;
            }
        }
    } catch (error) { return move(error); }
    if (matched || (address === null && !dns && common(host, certificate.subject))) return null;
    return new Error("ERR_TLS_CERT_ALTNAME_INVALID: Hostname/IP does not match certificate's altnames");
}
