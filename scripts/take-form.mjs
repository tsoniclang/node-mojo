// Copies the files of form.json from the named commit of the source repository. The source is found in the folder
// that FORM_SOURCE names, or beside this repository.
import { execFileSync } from "node:child_process";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

export const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const forms = JSON.parse(readFileSync(join(root, "form.json"), "utf8"));

export const files = new Map();
for (const [source, { commit, files: paths }] of Object.entries(forms)) {
    const override = source === "node-js" ? process.env.FORM_SOURCE : process.env.GLOBALS_MOJO;
    const folder = resolve(override ?? join(root, "..", source));
    for (const entry of paths) {
        const [original, path] = typeof entry === "string" ? [entry, entry] : entry;
        if (files.has(path)) throw new Error("Duplicate copied file " + path);
        files.set(path, { folder, commit, original });
    }
}

export function taken(path) {
    const { folder, commit, original } = files.get(path);
    return execFileSync("git", ["-C", folder, "show", `${commit}:${original}`], { maxBuffer: 16 * 1024 * 1024 });
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
    for (const path of files.keys()) {
        mkdirSync(dirname(join(root, path)), { recursive: true });
        writeFileSync(join(root, path), taken(path));
        console.log(path);
    }
}
