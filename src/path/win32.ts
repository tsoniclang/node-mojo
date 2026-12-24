// The rules of `path.win32` of Node. Nothing here reads the file system or depends on a platform.
import { cwd, env } from "../process";
import { extensionOf, reduced, withoutSuffix } from "./parts";
import { Root, after, isDriveLetter, isSeparator, rootOf, shareOf, startsWithDrive } from "./win32root";

export function basename(path: string): string { return lastPart(path); }

export function basename(path: string, suffix: string): string {
    return suffix === path ? "" : withoutSuffix(lastPart(path), suffix);
}

export function dirname(path: string): string {
    if (path.isEmpty) return ".";
    const second = after(path, path.start);
    if (second === path.end) return isSeparator(path.start.code) ? path : ".";
    // Where the root ends, if there is one, and from where separators count.
    let root: Position | null = null;
    let floor = path.start;
    if (isSeparator(path.start.code)) {
        floor = second;
        const share = shareOf(path);
        if (share !== null) {
            if (share.end === path.end) return path;
            floor = after(path, share.end);
        }
        root = floor;
    } else if (startsWithDrive(path)) {
        floor = after(path, second);
        if (isSeparator(floor.code)) floor = after(path, floor);
        root = floor;
    }
    const found = lastSeparator(path, floor) ?? root;
    if (found === null) return ".";
    return path.slice(path.start, found);
}

export function extname(path: string): string { return extensionOf(lastPart(path)); }

export function isAbsolute(path: string): boolean {
    if (isSeparator(path.start.code)) return true;
    if (!startsWithDrive(path)) return false;
    return isSeparator(after(path, after(path, path.start)).code);
}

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
    if (after(path, path.start) === path.end) return path === "/" ? "\\" : path;
    let root = rootOf(path);
    if (isSeparator(path.start.code)) {
        const share = shareOf(path);
        if (share !== null && share.server !== "." && share.server !== "?" && share.end === path.end) {
            // Only the share: there is nothing to normalize behind it.
            return "\\\\" + share.server + "\\" + share.name + "\\";
        }
        if (share !== null && (share.server === "." || share.server === "?")) root = deviceRoot(path, root);
    } else if (root.device.isEmpty) {
        const reserved = reservedRoot(path);
        if (reserved !== null) root = move(reserved);
    }
    let tail = root.end === path.end ? "" : cleaned(path.slice(root.end), !root.absolute);
    if (tail.isEmpty && !root.absolute) tail = ".";
    if (!tail.isEmpty && endsWithSeparator(path, path.end)) tail += "\\";
    return guarded(path, root, tail);
}

export function relative(from: string, to: string): string {
    if (from === to) return "";
    const source = resolve(from);
    const target = resolve(to);
    if (source.lower() === target.lower()) return "";
    const left = names(source);
    const right = names(target);
    let shared: uint32 = 0;
    while (shared < left.count && shared < right.count && left[shared].lower() === right[shared].lower()) shared += 1;
    if (shared === 0 && left.count > 0 && right.count > 0) return target;
    let result: string[] = [];
    for (let i: uint32 = shared; i < left.count; i += 1) result.add("..");
    for (let i: uint32 = shared; i < right.count; i += 1) result.add(right[i]);
    return result.join("\\");
}

export function resolve(a: string): string {
    // Node gives the working folder itself for these, with the separators of Windows.
    if (a.isEmpty || a === ".") {
        const folder = cwd();
        if (isSeparator(folder.start.code)) return folder.split("/").join("\\");
    }
    return resolveAll([a]);
}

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

export function sep(): string { return "\\"; }

function cleaned(path: string, above: boolean): string {
    return reduced(path.split("\\").join("/"), above).split("/").join("\\");
}

// "\\?\COM1:" keeps the reserved name as a part of its root.
function deviceRoot(path: string, root: Root): Root {
    const colon = path.find(":");
    if (colon === null || colon < root.end) return new Root(root.device, root.end, true);
    const name = path.slice(root.end, after(path, colon));
    if (!isReserved(path.slice(root.end, colon))) return new Root(root.device, root.end, true);
    return new Root("\\\\?\\" + name, after(path, colon), true);
}

// The working folder of a drive, as the system of Windows keeps it in a variable.
function driveFolder(device: string): string {
    const folder = env("=" + device) ?? cwd();
    const second = after(folder, folder.start);
    const third = after(folder, second);
    const start = folder.slice(folder.start, third);
    if (start.lower() !== device.lower() && (third.code ?? 0) === "\\".code) return device + "\\";
    return folder;
}

function endsWithSeparator(path: string, end: Position): boolean {
    return isSeparator((end.previous() ?? path.start).code);
}

// Keeps a relative result from being read as a path with a drive or a device.
function guarded(path: string, root: Root, tail: string): string {
    if (!root.absolute && root.device.isEmpty && path.contains(":")) {
        if (startsWithDrive(tail)) return ".\\" + tail;
        const pieces = path.split(":");
        for (let i: uint32 = 1; i < pieces.count; i += 1) {
            const open = i + 1 === pieces.count && pieces[i].isEmpty;
            if (open || isSeparator(pieces[i].start.code)) return ".\\" + tail;
        }
    }
    if (isReserved(beforeColon(path))) return ".\\" + root.device + tail;
    return root.absolute ? root.device + "\\" + tail : root.device + tail;
}

// The text before the first ":". Without one Node takes all but the last character.
function beforeColon(path: string): string {
    const colon = path.find(":") ?? path.end.previous() ?? path.start;
    return path.slice(path.start, colon);
}

function isReserved(name: string): boolean {
    const upper = name.upper();
    if (upper === "CON" || upper === "PRN" || upper === "AUX" || upper === "NUL") return true;
    if (!upper.startsWith("COM") && !upper.startsWith("LPT")) return false;
    const digit = upper.slice(after(upper, after(upper, after(upper, upper.start))));
    return digit === "1" || digit === "2" || digit === "3" || digit === "4" || digit === "5" || digit === "6"
        || digit === "7" || digit === "8" || digit === "9" || digit === "¹" || digit === "²" || digit === "³";
}

function joinAll(inputs: Slice<string>): string {
    let used: string[] = [];
    for (const input of inputs) {
        if (!input.isEmpty) used.add(input);
    }
    if (used.count === 0) return ".";
    let joined = used.join("\\");
    if (!beginsShare(used[0])) joined = withOneSeparator(joined);
    // Reserved names are not normalized.
    for (const part of joined.split("\\")) {
        const colon = part.find(":");
        if (colon !== null && isReserved(part.slice(part.start, colon))) return joined.split("/").join("\\");
    }
    return normalize(joined);
}

// Exactly two separators and then a name: the caller means a share of a server.
function beginsShare(path: string): boolean {
    const second = after(path, path.start);
    if (!isSeparator(path.start.code) || !isSeparator(second.code)) return false;
    const third = after(path, second);
    return third !== path.end && !isSeparator(third.code);
}

function withOneSeparator(path: string): string {
    let place = path.start;
    let found: uint32 = 0;
    while (isSeparator(place.code)) {
        place = after(path, place);
        found += 1;
    }
    return found < 2 ? path : "\\" + path.slice(place);
}

// The last part, not counting a drive in front and separators at the end.
function lastPart(path: string): string {
    const floor = startsWithDrive(path) ? after(path, after(path, path.start)) : path.start;
    let end = path.end;
    while (end !== floor && endsWithSeparator(path, end)) end = end.previous() ?? floor;
    let start = end;
    while (start !== floor && !endsWithSeparator(path, start)) start = start.previous() ?? floor;
    return path.slice(start, end);
}

// The separator in front of the last part, at `floor` or behind it.
function lastSeparator(path: string, floor: Position): Position | null {
    let place = path.end;
    let inName = false;
    while (place !== floor) {
        const before = place.previous() ?? floor;
        if (!isSeparator(before.code)) inName = true;
        else if (inName) return before;
        place = before;
    }
    return null;
}

// The parts of a resolved path.
function names(path: string): string[] {
    let found: string[] = [];
    for (const part of path.split("\\")) {
        if (!part.isEmpty) found.add(part);
    }
    return move(found);
}

// "CON:x" has the reserved name as its device.
function reservedRoot(path: string): Root | null {
    const colon = path.find(":");
    if (colon === null || colon === path.start || !isReserved(path.slice(path.start, colon))) return null;
    const end = after(path, colon);
    return new Root(path.slice(path.start, end), end, false);
}

function resolveAll(inputs: Slice<string>): string {
    let device = "";
    let tail = "";
    let absolute = false;
    let left = inputs.count;
    let last = false;
    while (!last) {
        let path = "";
        if (left > 0) {
            left -= 1;
            path = inputs[left];
        } else {
            path = device.isEmpty ? cwd() : driveFolder(device);
            last = true;
        }
        if (path.isEmpty) continue;
        const root = rootOf(path);
        if (!root.device.isEmpty) {
            if (device.isEmpty) device = root.device;
            // A path of another device does not apply.
            else if (root.device.lower() !== device.lower()) continue;
        }
        if (!absolute) {
            tail = path.slice(root.end) + "\\" + tail;
            absolute = root.absolute;
        }
        if (absolute && !device.isEmpty) break;
    }
    const cleanedTail = cleaned(tail, !absolute);
    if (absolute) return device + "\\" + cleanedTail;
    const result = device + cleanedTail;
    return result.isEmpty ? "." : result;
}
