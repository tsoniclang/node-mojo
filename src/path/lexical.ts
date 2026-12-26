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

// The parts between "/" without empty ones and ".", with each ".." applied. `above` keeps a ".." that has no part
// before it.
export function reduced(path: string, above: boolean): string {
    let parts = path.split("/");
    let count: uint32 = 0;
    for (let i: uint32 = 0; i < parts.count; i += 1) {
        const part: borrow<string> = parts[i];
        if (part.isEmpty || part === ".") continue;
        if (part === "..") {
            if (count > 0 && parts[count - 1] !== "..") {
                count -= 1;
                continue;
            }
            if (!above) continue;
        }
        if (count !== i) parts.exchange(count, i);
        count += 1;
    }
    return parts.slice(0, count).join("/");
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
