// Owns the path, query and fragment states of the URL Standard.
import { addEncoded, controlSet, fragmentSet, pathSet, querySet, specialQuerySet, textOfBytes } from "./percent";
import { isSpecial, UrlRecord } from "./record";

function at(input: Slice<uint32>, i: uint32): uint32 {
    return i < input.count ? input[i] : 0;
}

function isAlpha(c: uint32): boolean {
    return (c >= "a".code && c <= "z".code) || (c >= "A".code && c <= "Z".code);
}

export function startsWithDriveLetter(input: Slice<uint32>, i: uint32): boolean {
    if (i >= input.count || input.count - i < 2 || !isAlpha(input[i])) return false;
    if (input[i + 1] !== ":".code && input[i + 1] !== "|".code) return false;
    if (input.count - i === 2) return true;
    const next = input[i + 2];
    return next === "/".code || next === "\\".code || next === "?".code || next === "#".code;
}

// Two characters: a letter, then the mark.
function isLetterAnd(segment: string, mark: string): boolean {
    if (segment.byteCount !== 2 || !segment.endsWith(mark)) return false;
    const first = segment.start.code;
    return first !== null && isAlpha(first);
}

export function isNormalizedDriveLetter(segment: string): boolean {
    return isLetterAnd(segment, ":");
}

export function shortenPath(url: mut<UrlRecord>): void {
    if (url.scheme === "file" && url.segments.count === 1 && isNormalizedDriveLetter(url.segments[0])) return;
    const removed = url.segments.pop();
}

function dots(segment: string): uint32 {
    if (segment === ".") return 1;
    if (segment === "..") return 2;
    const size = segment.byteCount;
    if (size !== 3 && size !== 4 && size !== 6) return 0;
    if (!segment.startsWith("%") && !segment.startsWith(".")) return 0;
    const lower = segment.lower();
    if (lower === "%2e") return 1;
    if (lower === ".%2e" || lower === "%2e." || lower === "%2e%2e") return 2;
    return 0;
}

function addSegment(url: mut<UrlRecord>, segment: string, slash: boolean): void {
    const count = dots(segment);
    if (count === 2) {
        shortenPath(url);
        if (!slash) url.segments.add("");
    } else if (count === 1) {
        if (!slash) url.segments.add("");
    } else if (url.scheme === "file" && url.segments.count === 0 && isLetterAnd(segment, "|")) {
        const bar = segment.findLast("|");
        url.segments.add(bar === null ? segment : segment.slice(segment.start, bar) + ":");
    } else {
        url.segments.add(segment);
    }
}

export function parseFragment(url: mut<UrlRecord>, input: Slice<uint32>, start: uint32): void {
    let out: uint8[] = [];
    for (let i = start; i < input.count; i += 1) addEncoded(out, input[i], fragmentSet);
    url.fragment = textOfBytes(out);
}

export function parseQuery(url: mut<UrlRecord>, input: Slice<uint32>, start: uint32): void {
    const set = isSpecial(url.scheme) ? specialQuerySet : querySet;
    let out: uint8[] = [];
    let i = start;
    while (i < input.count && input[i] !== "#".code) {
        addEncoded(out, input[i], set);
        i += 1;
    }
    url.query = textOfBytes(out);
    if (i < input.count) parseFragment(url, input, i + 1);
}

// Reads what follows a path: nothing, a query or a fragment.
export function parseSuffix(url: mut<UrlRecord>, input: Slice<uint32>, i: uint32): void {
    if (at(input, i) === "?".code) parseQuery(url, input, i + 1);
    else if (at(input, i) === "#".code) parseFragment(url, input, i + 1);
}

// The segments from `start`. With `whole`, as for the setter of pathname, ? and # belong to the path.
export function parsePath(url: mut<UrlRecord>, input: Slice<uint32>, start: uint32, whole: boolean): void {
    const special = isSpecial(url.scheme);
    let segment: uint8[] = [];
    let i = start;
    while (true) {
        const c = at(input, i);
        const end = i >= input.count || (!whole && (c === "?".code || c === "#".code));
        const slash = i < input.count && (c === "/".code || (special && c === "\\".code));
        if (end || slash) {
            addSegment(url, textOfBytes(segment), slash);
            segment.clear();
        } else {
            addEncoded(segment, c, pathSet);
        }
        if (end) break;
        i += 1;
    }
    parseSuffix(url, input, i);
}

// The path start state: what follows the authority.
export function parsePathStart(url: mut<UrlRecord>, input: Slice<uint32>, start: uint32): void {
    const c = at(input, start);
    if (isSpecial(url.scheme)) {
        const slash = c === "/".code || c === "\\".code;
        parsePath(url, input, slash ? start + 1 : start, false);
        return;
    }
    if (c === "?".code || c === "#".code) parseSuffix(url, input, start);
    else if (start < input.count) parsePath(url, input, c === "/".code ? start + 1 : start, false);
}

export function parseOpaquePath(url: mut<UrlRecord>, input: Slice<uint32>, start: uint32): void {
    let out: uint8[] = [];
    let i = start;
    while (i < input.count && input[i] !== "?".code && input[i] !== "#".code) {
        const next = at(input, i + 1);
        if (input[i] === " ".code && (next === "?".code || next === "#".code)) addEncoded(out, " ".code, fragmentSet);
        else addEncoded(out, input[i], controlSet);
        i += 1;
    }
    url.opaque = textOfBytes(out);
    parseSuffix(url, input, i);
}
