// Builds each Mojo program of test/native against the native files and compares its output. A part "== path/name" of
// the output must be what the case of that name in node-js prints. The part "== own" must be empty: a check prints only
// if it fails.
//   node test/support/run.mjs [NAME…]
// The tree-removal client creates only isolated test folders in .temp/.
// MOJO is the command of Mojo 1.3.0, else "mojo". NODE_JS is the folder of node-js, else the one beside this repository.
import { combined } from "./modules.mjs";
import { execFile } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, readdirSync, symlinkSync, writeFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "../.."), wanted = process.argv.slice(2);
const cases = join(process.env.NODE_JS ?? join(root, "../node-js"), "contract/cases"), mojo = process.env.TSONIC_MOJO ?? process.env.MOJO ?? "mojo";
const programs = readdirSync(join(root, "test/native")).filter(file => file.endsWith(".mojo") && file !== "check.mojo")
    .map(file => file.slice(0, -5)).filter(name => wanted.length === 0 || wanted.includes(name)).sort();

if (!wanted.length || wanted.includes("modules")) programs.push("modules");

mkdirSync(join(root, ".temp"), { recursive: true });
const work = mkdtempSync(join(root, ".temp/native-"));

// Use the source tree as a package, with the same relative imports as an installed build.
const native = join(work, "modules/tsonic_native/node_mojo");
mkdirSync(dirname(native), { recursive: true });
symlinkSync(join(root, "src"), native, "dir");
const driver = resolve(process.env.TSONIC_DRIVER ?? join(root, "../tsonic-mojo/test/support/client.mjs"));
const runtime = resolve(dirname(driver), "../../dist/mojo/tsonic_runtime");
const modules = join(work, "modules/tsonic_runtime");
mkdirSync(modules);
writeFileSync(join(modules, "__init__.mojo"), "");
for (const file of readdirSync(runtime)) {
    if (file.endsWith(".mojo") && file !== "__init__.mojo") symlinkSync(join(runtime, file), join(modules, file));
}
const mac = process.platform === "darwin";
const target = process.env.TSONIC_MOJO_ROOT ?? resolve(dirname(driver), "../..");
const { memoryCheck } = await import(join(target, "test/support/build.mjs"));
const memory = memoryCheck();
function limits(seconds) {
    if (mac) {
        return [process.execPath, join(target, "test/support/darwin.mjs"), seconds, "6144"];
    }
    return process.env.TSONIC_MOJO_SCOPE === "inherit" ? ["timeout", seconds] : ["systemd-run","--user", "--scope", "-q", "-p", "MemoryMax=6G", "-p", "MemorySwapMax=0",
    "-p", "TasksMax=200", "-p", "CPUQuota=300%", "timeout", seconds];
}

function run(program, inputs, options) {
    return new Promise(done => execFile(program, inputs, { maxBuffer: 16 * 1024 * 1024, ...options }, (error, output, errors) => done({ ok: error === null, output, errors: errors + (error?.code ?? "") })));
}

function expected(output) {
    return [...output.matchAll(/^== (.*)$/gm)].map(([line, name]) => name === "own" ? line + "\n" : line + "\n" + readFileSync(join(cases, name + ".out"), "utf8")).join("");
}

async function check(name, mode) {
    console.log(process.platform, name, mode.name);
    const binary = join(work, name + ".bin");
    const [program, ...args] = limits("300");
    const source = name === "modules" ? combined(work, root, runtime) : join(root, "test/native", name + ".mojo");
    const built = await run(program, [...args,
        mojo, "build", ...(process.platform === "darwin" ? ["-j", "2"] : []), ...mode.flags, "-I", join(work, "modules"), "-I", join(root, "test/native"), source, "-o", binary], {});
    if (!built.ok) return built.output + built.errors;
    const env = { ...process.env, NODE_MOJO_SET: "x=y é", NODE_MOJO_EMPTY: "" };
    const [command, ...inputs] = limits("45");
    const { ok, output, errors } = await run(command, [...inputs, binary, "one two", "é"], { cwd: work, env, timeout: 60000 });
    if (!ok) return output + errors.slice(0, 4000);
    if (name === "process" && errors !== "0123456789".repeat(20000)) return "Incomplete stderr write";
    if (mode !== optimized && errors) return errors.slice(0, 4000);
    const want = expected(output);
    if (output !== want || !output) return `wanted:\n${want}\nis:\n${output}`;
    if (memory.leaks && mode === optimized && ["callback", "stream", "process", "fs", "fsremove"].includes(name)) {
        console.log(process.platform, name, "leaks with MallocScribble and MallocStackLogging");
        const [supervisor, ...prefix] = limits("150");
        const cwd = mkdtempSync(join(work, name + "-"));
        const result = await run(supervisor, [...prefix, "--leaks", binary, "one two", "é"], { cwd, env });
        if (!result.ok || /^FAIL /m.test(result.output)) return "leaks\n" + result.output + result.errors.slice(-4000);
    }
    return null;
}

const optimized = { name: "optimized", flags: ["-O3"] };
const thread = { name: "thread", flags: ["-O1", "--sanitize", "thread"] };
function builds(name) {
    const modes = [optimized];
    if (!memory.leaks && (name === "stream" || name === "callback")) modes.push(memory);
    if (name === "stream") modes.push(thread);
    return modes;
}

const failed = [];
let next = 0;
await Promise.all(Array.from({ length: 2 }, async () => {
    while (next < programs.length) {
        const name = programs[next++];
        const errors = [];
        for (const mode of builds(name)) {
            const reason = await check(name, mode);
            if (reason !== null) errors.push(`${mode.name}\n${reason}`);
        }
        if (errors.length) failed.push(`FAIL ${name}\n${errors.join("\n")}`);
    }
}));
for (const text of failed) console.log(text);
console.log(`${programs.length - failed.length} of ${programs.length} programs passed`);
process.exitCode = failed.length === 0 && programs.length > 0 ? 0 : 1;
