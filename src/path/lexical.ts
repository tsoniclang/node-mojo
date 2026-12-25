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

// Node keeps trailing separators when a longer suffix matches the whole component.
export function withoutSuffix(path: string, start: Position, end: Position, suffix: string): string {
    const name = path.slice(start, end);
    if (suffix.isEmpty) return name;
    if (suffix === path) return "";
    if (name === suffix) return name;
    if (name.endsWith(suffix)) return name.slice(name.start, name.findLast(suffix) ?? name.end);
    if (suffix.endsWith(name) && suffix.offset16(suffix.end) <= path.offset16(path.end)) return path.slice(start);
    return name;
}
