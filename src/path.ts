// The rules of Node for paths with "/". Nothing here reads the file system or depends on a platform.
import { cwd } from "./process";

export function basename(path: string): string { return lastPart(path); }

export function basename(path: string, suffix: string): string {
    if (suffix === path) return "";
    const name = lastPart(path);
    if (suffix.isEmpty || name === suffix || !name.endsWith(suffix)) return name;
    return name.slice(name.start, name.findLast(suffix) ?? name.end);
}

export function dirname(path: string): string {
    if (path.isEmpty) return ".";
    const absolute = path.startsWith("/");
    // The separator in front of the last part. The first character is never that one.
    const before = partStart(path, trimmed(path)).previous();
    if (before === null || before === path.start) return absolute ? "/" : ".";
    if (absolute && (path.start.next() ?? path.start) === before) return "//";
    return path.slice(path.start, before);
}

export function extname(path: string): string {
    const name = lastPart(path);
    if (name === "..") return "";
    const dot = name.findLast(".");
    if (dot === null || dot === name.start) return "";
    return name.slice(dot);
}

export function isAbsolute(path: string): boolean { return path.startsWith("/"); }

export function join(a: string): string { return joinAll([a]); }

export function join(a: string, b: string): string { return joinAll([a, b]); }

export function join(a: string, b: string, c: string): string { return joinAll([a, b, c]); }

export function join(a: string, b: string, c: string, d: string): string { return joinAll([a, b, c, d]); }

export function join(a: string, b: string, c: string, d: string, e: string): string {
    return joinAll([a, b, c, d, e]);
}

export function join(a: string, b: string, c: string, d: string, e: string, f: string): string {
    return joinAll([a, b, c, d, e, f]);
}

export function join(a: string, b: string, c: string, d: string, e: string, f: string, g: string): string {
    return joinAll([a, b, c, d, e, f, g]);
}

export function join(
    a: string, b: string, c: string, d: string, e: string, f: string, g: string, h: string
): string {
    return joinAll([a, b, c, d, e, f, g, h]);
}

export function normalize(path: string): string {
    if (path.isEmpty) return ".";
    const absolute = path.startsWith("/");
    let result = reduced(path, !absolute);
    if (result.isEmpty) {
        if (absolute) return "/";
        return path.endsWith("/") ? "./" : ".";
    }
    if (path.endsWith("/")) result += "/";
    return absolute ? "/" + result : result;
}

export function relative(from: string, to: string): string {
    const source = resolve(from);
    const target = resolve(to);
    if (source === target) return "";
    const left = parts(source);
    const right = parts(target);
    let shared: uint32 = 0;
    while (shared < left.count && shared < right.count && left[shared] === right[shared]) shared += 1;
    let result: string[] = [];
    for (let i: uint32 = shared; i < left.count; i += 1) result.add("..");
    for (let i: uint32 = shared; i < right.count; i += 1) result.add(right[i]);
    return result.join("/");
}

export function resolve(a: string): string { return resolveAll([a]); }

export function resolve(a: string, b: string): string { return resolveAll([a, b]); }

export function resolve(a: string, b: string, c: string): string { return resolveAll([a, b, c]); }

export function resolve(a: string, b: string, c: string, d: string): string { return resolveAll([a, b, c, d]); }

export function resolve(a: string, b: string, c: string, d: string, e: string): string {
    return resolveAll([a, b, c, d, e]);
}

export function resolve(a: string, b: string, c: string, d: string, e: string, f: string): string {
    return resolveAll([a, b, c, d, e, f]);
}

export function resolve(a: string, b: string, c: string, d: string, e: string, f: string, g: string): string {
    return resolveAll([a, b, c, d, e, f, g]);
}

export function resolve(
    a: string, b: string, c: string, d: string, e: string, f: string, g: string, h: string
): string {
    return resolveAll([a, b, c, d, e, f, g, h]);
}

export function sep(): string { return "/"; }

function joinAll(inputs: Slice<string>): string {
    let used: string[] = [];
    for (const input of inputs) {
        if (!input.isEmpty) used.add(input);
    }
    if (used.count === 0) return ".";
    return normalize(used.join("/"));
}

function lastPart(path: string): string {
    const end = trimmed(path);
    return path.slice(partStart(path, end), end);
}

// Where the part that ends at `end` begins.
function partStart(path: string, end: Position): Position {
    let place = end;
    while (true) {
        const before = place.previous();
        if (before === null || (before.code ?? 0) === "/".code) return place;
        place = before;
    }
}

function parts(path: string): string[] {
    let found: string[] = [];
    for (const part of path.split("/")) {
        if (!part.isEmpty) found.add(part);
    }
    return move(found);
}

// The parts without empty ones and ".", with each ".." applied. `above` keeps a ".." that has no part before it.
function reduced(path: string, above: boolean): string {
    let kept: string[] = [];
    for (const part of path.split("/")) {
        if (part.isEmpty || part === ".") continue;
        if (part !== "..") {
            kept.add(part);
            continue;
        }
        const last = kept.pop();
        if (last !== null && last !== "..") continue;
        if (last !== null) kept.add(last);
        if (above) kept.add("..");
    }
    return kept.join("/");
}

function resolveAll(inputs: Slice<string>): string {
    let result = "";
    let absolute = false;
    let index = inputs.count;
    while (index > 0 && !absolute) {
        index -= 1;
        const input = inputs[index];
        if (input.isEmpty) continue;
        result = input + "/" + result;
        absolute = input.startsWith("/");
    }
    if (!absolute) result = cwd() + "/" + result;
    return "/" + reduced(result, false);
}

// The place behind the last character that is not a "/".
function trimmed(path: string): Position {
    let place = path.end;
    while (true) {
        const before = place.previous();
        if (before === null || (before.code ?? 0) !== "/".code) return place;
        place = before;
    }
}
