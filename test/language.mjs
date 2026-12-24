// Builds the Tsonic files of this library with tsonic-js, each native file replaced by a stand-in for Node, and runs
// the cases of node-js with it. This proves the code that is written in the language. It proves nothing about Mojo.
//   node test/language.mjs [PART…]
// NODE_JS is the folder of node-js, else the one beside this repository. TSONIC_JS is the start file of tsonic-js,
// else the installed command is used.
import { execFile } from "node:child_process";
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, symlinkSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { folder as pathFolder, pathCase } from "./paths.mjs";

const root = join(dirname(fileURLToPath(import.meta.url)), ".."), parts = process.argv.slice(2);
const cases = join(process.env.NODE_JS ?? join(root, "../node-js"), "contract/cases");
const command = process.env.TSONIC_JS === undefined ? ["tsonic-js"] : [process.execPath, resolve(process.env.TSONIC_JS)];
// The modules with a Task are not written yet.
const names = readdirSync(cases, { recursive: true })
    .filter(name => name.endsWith(".ts") && !/promises|timers|programs|stat-everywhere/.test(name))
    .filter(name => parts.length === 0 || parts.some(part => name.includes(part))).sort();

mkdirSync(join(root, ".temp"), { recursive: true });
const work = mkdtempSync(join(root, ".temp/language-")), library = join(work, "library");
for (const file of readdirSync(join(root, "src"), { recursive: true }).filter(file => /\.(ts|json)$/.test(file))) {
    mkdirSync(dirname(join(library, "src", file)), { recursive: true });
    copyFileSync(join(root, "src", file), join(library, "src", file));
}
for (const file of readdirSync(join(root, "test/language"))) copyFileSync(join(root, "test/language", file), join(library, "src", file));
const settings = JSON.parse(readFileSync(join(root, "tsonic.json"), "utf8"));
// node:path/win32 is internal until node-js has its form; the test imports it.
writeFileSync(join(library, "tsonic.json"), JSON.stringify({ ...settings, targets: ["js"], internal: settings.internal.filter(name => name !== "path/win32") }));
writeFileSync(join(library, "package.json"), JSON.stringify({ name: "@tsonic/node-mojo", type: "module" }));

function run([program, ...inputs], cwd) {
    return new Promise(done => execFile(program, inputs, { cwd, timeout: 120000 }, (error, output, errors) => done({ ok: error === null, output, errors: errors + (error?.code ?? "") })));
}

// The many paths, as cases of their own.
const generated = ["path/many.ts", "path/windows.ts"];
mkdirSync(join(work, "cases/path"), { recursive: true });
for (const [index, name] of generated.entries()) {
    const many = pathCase(index === 1);
    writeFileSync(join(work, "cases", name), many.source);
    writeFileSync(join(work, "cases", name.replace(/ts$/, "out")), many.expected);
    if (parts.length === 0 || parts.some(part => name.includes(part))) names.push(name);
}
const folderOf = name => generated.includes(name) ? join(work, "cases") : cases;

async function check(name, folder) {
    mkdirSync(join(folder, "src"), { recursive: true });
    mkdirSync(join(folder, "node_modules/@tsonic"), { recursive: true });
    symlinkSync(library, join(folder, "node_modules/@tsonic/node-mojo"), "dir");
    copyFileSync(join(folderOf(name), name), join(folder, "src/main.ts"));
    writeFileSync(join(folder, "package.json"), JSON.stringify({ private: true, type: "module", dependencies: { "@tsonic/node-mojo": "*" } }));
    writeFileSync(join(folder, "tsonic.json"), JSON.stringify({ main: "src/main.ts", targets: ["js"] }));
    const built = await run([...command, "build"], folder);
    if (!built.ok) return built.output + built.errors;
    const { ok, output, errors } = await run([process.execPath, join(folder, "out/js/start.mjs")], generated.includes(name) ? pathFolder : folder);
    const wanted = readFileSync(join(folderOf(name), name.replace(/ts$/, "out")), "utf8");
    if (!ok) return output + errors;
    return output === wanted ? null : difference(wanted, output);
}

// The lines that differ, the first twenty.
function difference(wanted, given) {
    const is = given.split("\n");
    const lines = wanted.split("\n").flatMap((line, at) => line === is[at] ? [] : [`line ${at + 1}: wanted ${JSON.stringify(line)}, is ${JSON.stringify(is[at])}`]);
    return lines.slice(0, 20).join("\n");
}

const failed = [];
let next = 0;
await Promise.all(Array.from({ length: 2 }, async () => {
    while (next < names.length) {
        const name = names[next++], reason = await check(name, join(work, name.replace(/[/.]/g, "-")));
        if (reason !== null) failed.push(`FAIL ${name}\n${reason}`);
    }
}));
for (const text of failed) console.log(text);
console.log(`${names.length - failed.length} of ${names.length} cases passed`);
process.exitCode = failed.length === 0 && names.length > 0 ? 0 : 1;
