import { common, ICU } from "../intl/icu";
// Owns the host parser of the URL Standard.
import { endsInNumber, parseIpv4 } from "./ipv4";
import { parseIpv6 } from "./ipv6";
import { controlSet, decodeText, encodeText } from "./percent";

// The ASCII form of a domain by UTS 46, or null. Only for names outside ASCII.
declare function nativeDomainToAscii(service: ICU, domain: string): string | null;
declare function nativeDomainToUnicode(service: ICU, domain: string): string | null;

// The caller passes the ASCII hostname after parsing it.
export function unicodeHost(domain: string): string {
    if (!domain.startsWith("xn--") && !domain.contains(".xn--")) return domain;
    return nativeDomainToUnicode(common(), domain) ?? domain;
}

function isForbiddenHost(c: uint32): boolean {
    return c === 0 || c === 9 || c === 10 || c === 13 || c === 0x20 || c === "#".code || c === "/".code
        || c === ":".code || c === "<".code || c === ">".code || c === "?".code || c === "@".code || c === "[".code
        || c === "\\".code || c === "]".code || c === "^".code || c === "|".code;
}

function isForbiddenDomain(c: uint32): boolean {
    return isForbiddenHost(c) || c < 0x20 || c === "%".code || c === 0x7F;
}

function isPlainDomain(domain: string): boolean {
    for (const c of domain) if (c > 0x7F) return false;
    return true;
}

function toAscii(domain: string): string | null {
    if (isPlainDomain(domain)) return domain.lower();
    if (domain.contains("\x00")) return null;
    return nativeDomainToAscii(common(), domain);
}

function bracketed(input: Slice<uint32>): string | null {
    if (input.count < 2 || input[input.count - 1] !== "]".code) return null;
    return parseIpv6(input.slice(1, input.count - 1));
}

function textOfCharacters(input: Slice<uint32>): string | null {
    let parts: string[] = [];
    for (const c of input) {
        const part = string.fromCode(c);
        if (part === null) return null;
        parts.add(part);
    }
    return parts.join("");
}

// The host in its written form, or null if the text is no host. An opaque host is one of a scheme that is not special.
export function parseHost(input: Slice<uint32>, opaque: boolean): string | null {
    if (input.count > 0 && input[0] === "[".code) return bracketed(input);
    const text = textOfCharacters(input);
    if (text === null) return null;
    if (opaque) {
        for (const c of input) if (isForbiddenHost(c)) return null;
        return encodeText(text, controlSet);
    }
    const domain = toAscii(decodeText(text.toBytes()));
    if (domain === null || domain === "") return null;
    for (const c of domain) if (isForbiddenDomain(c)) return null;
    if (endsInNumber(domain)) return parseIpv4(domain);
    return domain;
}
