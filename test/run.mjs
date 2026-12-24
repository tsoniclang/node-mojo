// Builds each Mojo program of test/native against the native files and compares its output. A part "== path/name" of
// the output must be what the case of that name in node-js prints. The part "== own" must be empty: a check prints only
// if it fails.
//   node test/run.mjs [NAME…]
// fsremove deletes folder trees and runs only when it is named. What a program leaves stays in .temp/.
// MOJO is the command of Mojo 1.3.0, else "mojo". NODE_JS is the folder of node-js, else the one beside this repository.
import { execFile } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, readdirSync, symlinkSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), ".."), wanted = process.argv.slice(2);
const cases = join(process.env.NODE_JS ?? join(root, "../node-js"), "contract/cases"), mojo = process.env.MOJO ?? "mojo";
const programs = readdirSync(join(root, "test/native")).filter(file => file.endsWith(".mojo") && file !== "check.mojo")
    .map(file => file.slice(0, -5)).filter(name => wanted.length === 0 ? name !== "fsremove" : wanted.includes(name)).sort();

mkdirSync(join(root, ".temp"), { recursive: true });
const work = mkdtempSync(join(root, ".temp/native-"));

// One package with a link to every native file under its flat name, as a build of a program makes it.
const native = join(work, "modules/tsonic_native/node_mojo");
mkdirSync(native, { recursive: true });
for (const file of readdirSync(join(root, "src"), { recursive: true }).filter(file => file.endsWith(".mojo"))) {
    symlinkSync(join(root, "src", file), join(native, file.replaceAll("/", "_")));
}

function run(program, inputs, options) {
    return new Promise(done => execFile(program, inputs, { maxBuffer: 16 * 1024 * 1024, ...options }, (error, output, errors) => done({ ok: error === null, output, errors: errors + (error?.code ?? "") })));
}

function expected(output) {
    return [...output.matchAll(/^== (.*)$/gm)].map(([line, name]) => name === "own" ? line + "\n" : line + "\n" + readFileSync(join(cases, name + ".out"), "utf8")).join("");
}

async function check(name) {
    const binary = join(work, name);
    const built = await run("systemd-run", ["--user", "--scope", "-q", "-p", "MemoryMax=6G", "-p", "MemorySwapMax=0", "timeout", "600",
        mojo, "build", "-I", join(work, "modules"), "-I", join(root, "test/native"), join(root, "test/native", name + ".mojo"), "-o", binary], {});
    if (!built.ok) return built.output + built.errors;
    const env = { ...process.env, NODE_MOJO_SET: "x=y é", NODE_MOJO_EMPTY: "" };
    const { ok, output, errors } = await run(binary, ["one two", "é"], { cwd: work, env, timeout: 60000 });
    if (!ok) return output + errors.slice(0, 4000);
    const want = expected(output);
    return output === want && output !== "" ? null : `wanted:\n${want}\nis:\n${output}`;
}

const failed = [];
let next = 0;
await Promise.all(Array.from({ length: 2 }, async () => {
    while (next < programs.length) {
        const name = programs[next++], reason = await check(name);
        if (reason !== null) failed.push(`FAIL ${name}\n${reason}`);
    }
}));
for (const text of failed) console.log(text);
console.log(`${programs.length - failed.length} of ${programs.length} programs passed`);
process.exitCode = failed.length === 0 && programs.length > 0 ? 0 : 1;
