import { deepStrictEqual, strictEqual } from "node:assert";
import { spawnSync } from "node:child_process";
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { pathToFileURL } from "node:url";

const root = resolve(import.meta.dirname, "../..");
const driver = process.env.TSONIC_DRIVER ?? join(root, "../tsonic-mojo/test/support/client.mjs");
const { runClient } = await import(pathToFileURL(resolve(driver)));
mkdirSync(join(root, ".temp"), { recursive: true });
const work = mkdtempSync(join(root, ".temp/lifetimes-"));
mkdirSync(join(work, "src"));
writeFileSync(join(work, "src/__init__.mojo"), "");
for (const name of ["wake.ts", "wake.mojo", "wake.rules.json"]) {
    copyFileSync(join(root, "src/events", name), join(work, "src", name));
}
writeFileSync(join(work, "src/main.ts"), String.raw`import { Wake } from "./wake";
import { argv, stdin, stdout } from "node:process";

async function duplicate(signal: owned<Wake>): Task<void> {
    const first = signal.wait();
    try {
        await signal.wait();
        throw new Error("two waiters accepted");
    } catch (error) {
        if (!error.message.startsWith("ERR_INVALID_STATE:")) throw move(error);
    }
    signal.wake();
    await move(first);
}

export async function main(): Task<void> {
    if (argv().count === 2) {
        const signal = new Wake();
        await duplicate(copy(signal));
        { const cancelled = signal.wait(); }
        signal.wake();
        signal.wake();
        await signal.wait();
        await duplicate(copy(signal));
        stdout().write("wake\n");
        return;
    }
    const input = stdin();
    { const cancelled = input.read(); }
    const chunk = await input.read();
    if (chunk === null || chunk.count !== 65536) throw new Error("first read");
    input.close();
    await stdout().write(move(chunk));
}
`);
const result = await runClient(work, root);
strictEqual(result.code, 0, result.output + result.errors);
strictEqual(result.output, "wake\n");
const bytes = Buffer.alloc(131077);
for (let i = 0; i < bytes.length; ++i) bytes[i] = i % 251;
writeFileSync(join(work, "input"), bytes);
const prefix = Buffer.from("append here\n");
writeFileSync(join(work, "output"), prefix);
const copy = spawnSync("/bin/sh", ["-ec", '{ "$1" copy && cat; } <input >>output', "copy", ...result.command],
    { cwd: work, timeout: 15000, encoding: "utf8" });
if (copy.error) throw copy.error;
strictEqual(copy.status, 0, copy.stderr);
deepStrictEqual(readFileSync(join(work, "output")), Buffer.concat([prefix, bytes]));
console.log("Wake registration and redirected file positions passed");

// Each operation uses the program thread's environment. A class that
// invokes it cannot cross a Sendable boundary, even with no fields.
for (const call of ['env("X")', 'environment().set("X", "y")', 'environment().unset("X")', 'environment().names()']) {
    const client = mkdtempSync(join(root, ".temp/environment-"));
    mkdirSync(join(client, "src"));
    writeFileSync(join(client, "src/main.ts"), `import { env, environment } from "node:process";
class Access { read(): void { ${call}; } }
function send<T extends Sendable>(value: T): void {}
export function main(): void { send(new Access()); }
`);
    const refused = await runClient(client, root);
    const diagnostic = refused.output + refused.errors;
    strictEqual(refused.code, "build", diagnostic);
    strictEqual(refused.buildCode, 1, diagnostic);
    deepStrictEqual(diagnostic.match(/\b[A-Z]+\d{2}\b/g), ["SEND01"], diagnostic);
}
console.log("Environment operations require the program thread");
