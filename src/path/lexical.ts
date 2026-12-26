// What the rules of both kinds of path share.
import { ParsedPath } from "./parts";

// The extension of a last part, with its point.
export function extensionOf(name: string): string {
    if (name === "..") return "";
    const dot = name.findLast(".");
    if (dot === null || dot === name.start) return "";
    return name.slice(dot);
}

// The text a ParsedPath formats to, with the separator of one path syntax.
export function formatted(path: ParsedPath, separator: string): string {
    const dir = path.dir.isEmpty ? path.root : path.dir;
    let base = path.base;
    if (base.isEmpty) {
        let ext = path.ext;
        if (!ext.isEmpty && !ext.startsWith(".")) ext = "." + ext;
        base = path.name + ext;
    }
    if (dir.isEmpty) return base;
    if (dir === path.root) return dir + base;
    return dir + separator + base;
}

// Compact complete UTF-8 components into their original byte buffer. Only
// ASCII slash and dot have syntax. The write cursor never passes the read
// cursor. A root slash and leading relative parents cannot be popped.
export function reduced(path: string, above: boolean, rooted: boolean, trailing: boolean): string {
    let bytes = path.toBytes();
    const root: uint32 = rooted ? 1 : 0;
    let floor = root;
    let used = root;
    let read = root;
    while (read < bytes.count) {
        if (bytes[read] === 47) {
            read += 1;
            continue;
        }
        let first = read;
        while (read < bytes.count && bytes[read] !== 47) read += 1;
        const dot = bytes[first] === 46;
        if (dot && read - first === 1) continue;
        const parent = dot && read - first === 2 && bytes[first + 1] === 46;
        if (parent && used > floor) {
            while (used > floor && bytes[used - 1] !== 47) used -= 1;
            if (used > floor) used -= 1;
            continue;
        }
        if (parent && !above) continue;
        if (used > root) {
            bytes[used] = 47;
            used += 1;
        }
        if (used === first) {
            used = read;
        } else {
            while (first < read) {
                const byte = bytes[first];
                bytes[used] = byte;
                used += 1;
                first += 1;
            }
        }
        if (parent) floor = used;
    }
    if (used === 0) return "";
    if (trailing && used > root) {
        bytes[used] = 47;
        used += 1;
    }
    return string.fromBytes(bytes.slice(0, used)) ?? "";
}

// Node keeps trailing separators when a longer suffix matches the whole component.
export function withoutSuffix(path: string, start: Position, end: Position, suffix: string): string {
    const name = path.slice(start, end);
    if (suffix.isEmpty) return name;
    if (suffix === path) return "";
    if (name === suffix) return name;
    if (name.endsWith(suffix)) return name.slice(name.start, name.findLast(suffix) ?? name.end);
    if (suffix.endsWith(name) && suffix.byteCount <= path.byteCount) return path.slice(start);
    return name;
}
