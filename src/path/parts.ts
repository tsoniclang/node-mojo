// What the rules of both kinds of path share.

// The extension of a last part, with its point.
export function extensionOf(name: string): string {
    if (name === "..") return "";
    const dot = name.findLast(".");
    if (dot === null || dot === name.start) return "";
    return name.slice(dot);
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

// A last part without the suffix, unless the part is the suffix.
export function withoutSuffix(name: string, suffix: string): string {
    if (suffix.isEmpty || name === suffix || !name.endsWith(suffix)) return name;
    return name.slice(name.start, name.findLast(suffix) ?? name.end);
}
