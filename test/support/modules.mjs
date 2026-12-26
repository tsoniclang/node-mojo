// One compilation unit so every package must agree on the C ABI.
import { readFileSync, readdirSync, symlinkSync, writeFileSync } from "node:fs";
import { join, sep } from "node:path";

function imports(packageName, source, prefix, body) {
    const names = [];
    const files = readdirSync(source, { recursive: true }).filter(file => file.endsWith(".mojo")).sort();
    if (!files.length) throw new Error(`No Mojo modules in ${source}`);
    for (const file of files) {
        const parts = file.slice(0, -5).split(sep);
        if (parts.at(-1) === "__init__") parts.pop();
        const path = [packageName, ...parts].join(".");
        const name = [prefix, ...parts].join("_");
        names.push(`import ${path} as ${name}`);
        const text = readFileSync(join(source, file), "utf8");
        const use = new RegExp(`\\b${name}(?:\\.\\w+)+(?:\\[[^\\]\\n]+\\])?\\(`);
        const used = /^(?:def|struct) /m.test(text) ? use.test(body) : body.includes(name + ".");
        if (/^(?:def|struct|trait) /m.test(text) && !used) {
            throw new Error(`Exercise ${path} in test/support/modules.mojo`);
        }
    }
    return names;
}

export function combined(work, root, runtime) {
    const globals = join(process.env.GLOBALS_MOJO ?? join(root, "../globals-mojo"), "src");
    symlinkSync(globals, join(work, "modules/tsonic_native/globals_mojo"), "dir");
    const body = readFileSync(join(root, "test/support/modules.mojo"), "utf8");
    const lines = [
        ...imports("tsonic_runtime", runtime, "rt", body),
        ...imports("tsonic_native.globals_mojo", globals, "web", body),
        ...imports("tsonic_native.node_mojo", join(root, "src"), "node", body),
        body
    ];
    const program = join(work, "modules.mojo");
    writeFileSync(program, lines.join("\n"));
    return program;
}
