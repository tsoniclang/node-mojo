// Copies the files of form.json from the named commit of the source repository. The source is found in the folder
// that FORM_SOURCE names, or beside this repository.
import { execFileSync } from "node:child_process";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

export const root = join(dirname(fileURLToPath(import.meta.url)), "..");
export const form = JSON.parse(readFileSync(join(root, "form.json"), "utf8"));
const source = resolve(process.env.FORM_SOURCE ?? join(root, "..", form.source));

export function taken(path) {
    return execFileSync("git", ["-C", source, "show", `${form.commit}:${path}`], { maxBuffer: 16 * 1024 * 1024 });
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
    for (const path of form.files) {
        mkdirSync(dirname(join(root, path)), { recursive: true });
        writeFileSync(join(root, path), taken(path));
        console.log(path);
    }
}
