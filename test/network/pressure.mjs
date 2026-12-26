import { METHODS, STATUS_CODES } from "node:http";
import { X509Certificate } from "node:crypto";
import { spawnSync } from "node:child_process";
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { pathToFileURL } from "node:url";

const root = resolve(import.meta.dirname, "../..");
const driver = process.env.TSONIC_DRIVER ?? join(root, "../tsonic-mojo/test/support/client.mjs");
const { runClient } = await import(pathToFileURL(resolve(driver)));
mkdirSync(join(root, ".temp"), { recursive: true });
const work = mkdtempSync(join(root, ".temp/pressure-"));
mkdirSync(join(work, "src"));
copyFileSync(join(import.meta.dirname, "pressure.ts"), join(work, "src/main.ts"));
const result = await runClient(work, root);
if (!result.ok) throw new Error(result.output + result.errors);
if (result.code !== 0 || result.output !== "ok\n") {
    console.error("FAIL end after input EOF", result.code, result.output, result.errors);
    process.exitCode = 1;
}

const lines = readFileSync(join(work, "src/main.ts"), "utf8").split("\n");
for (const [name, message] of [["timer", "socket timer failed"], ["error", "socket error listener failed"]]) {
    const line = lines.findIndex(value => value.includes(`throw new Error("${message}")`));
    const location = `src/main.ts:${line + 1}:`;
    const test = spawnSync(result.command[0], [], { env: { ...process.env, TSONIC_LISTEN_CASE: name },
        cwd: work, timeout: 10000, encoding: "utf8" });
    if (line < 0 || test.status !== 1 || !test.stderr.includes(message) || !test.stderr.includes(location)) {
        throw new Error("expected " + message + " at " + location + " got " + test.stderr);
    }
}

for (const [name, limit] of [["ipv4", "RestrictAddressFamilies=~AF_INET6"], ["files", "LimitNOFILE=32"]]) {
    if (process.platform === "darwin" && name === "ipv4") {
        console.log("SKIP pressure/ipv4 requires systemd RestrictAddressFamilies to disable IPv6");
        continue;
    }
    const test = process.platform === "darwin"
        ? spawnSync("/bin/sh", ["-c", 'ulimit -n 32 && exec "$@"', "limit", ...result.command],
            { cwd: work, env: { ...process.env, TSONIC_LISTEN_CASE: name }, timeout: 15000, encoding: "utf8" })
        : spawnSync("systemd-run", [
            "--user", "--quiet", "--wait", "--pipe", "--collect", "--working-directory=" + work,
            "-p", "MemoryMax=512M", "-p", "MemorySwapMax=0", "-p", "CPUQuota=200%", "-p", "TasksMax=64",
            "-p", "RuntimeMaxSec=20", "-p", limit, "--setenv=TSONIC_LISTEN_CASE=" + name,
            "timeout", "15", ...result.command
        ], { timeout: 25000, encoding: "utf8" });
    if (test.error) throw test.error;
    if (test.status !== 0 || test.stdout !== "ok\n") {
        console.error("FAIL listener", name, test.status, test.stdout, test.stderr);
        process.exitCode = 1;
    }
}

if (!process.exitCode) console.log(process.platform === "darwin"
    ? "Socket half-close and descriptor recovery passed"
    : "Socket half-close, IPv4 fallback and descriptor recovery passed");

function identity(folder, id) {
    const generate = spawnSync("openssl", [
        "req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:prime256v1", "-nodes", "-days", "1",
        "-subj", "/CN=localhost/O=" + id, "-addext", "subjectAltName=DNS:localhost,IP:127.0.0.1",
        "-keyout", id + ".key", "-out", id + ".crt"
    ], { cwd: folder, timeout: 15000, encoding: "utf8" });
    if (generate.error) throw generate.error;
    if (generate.status !== 0) throw new Error(generate.stderr);
    const cert = new X509Certificate(readFileSync(join(folder, id + ".crt"))).toLegacyObject();
    return [JSON.stringify(cert.subject), JSON.stringify(cert.issuer), cert.subjectaltname,
        cert.valid_from, cert.valid_to, cert.fingerprint256, ""].join("\n");
}

const tls = mkdtempSync(join(root, ".temp/secure-"));
mkdirSync(join(tls, "src"));
copyFileSync(join(import.meta.dirname, "tls.ts"), join(tls, "src/main.ts"));
const expected = identity(tls, "old") + identity(tls, "new");
const secure = await runClient(tls, root);
if (!secure.ok || secure.code !== 0 || secure.output !== expected) {
    throw new Error("TLS replacement and final write failed " + secure.code + "\n" + secure.output + secure.errors +
        "\nExpected peer certificates\n" + expected);
}
console.log("TLS replacement, peer snapshots and half-close passed");

async function application(name, expected) {
    const folder = mkdtempSync(join(root, ".temp/" + name + "-"));
    mkdirSync(join(folder, "src"));
    copyFileSync(join(import.meta.dirname, name + ".ts"), join(folder, "src/main.ts"));
    if (name === "https") {
        for (const source of ["old.crt", "old.key", "new.crt", "new.key"]) {
            copyFileSync(join(tls, source), join(folder, source));
        }
        const pfx = spawnSync("openssl", [
            "pkcs12", "-export", "-in", "new.crt", "-inkey", "new.key", "-out", "new.pfx", "-passout", "pass:"
        ], { cwd: folder, timeout: 15000, encoding: "utf8" });
        if (pfx.error) throw pfx.error;
        if (pfx.status !== 0) throw new Error(pfx.stderr);
    }
    const run = await runClient(folder, root);
    if (!run.ok || run.code !== 0 || run.output !== expected) {
        throw new Error(name + " failed " + run.code + "\n" + run.output + run.errors + "\nExpected\n" + expected);
    }
}

const status = Object.entries(STATUS_CODES).map(([number, label]) => number + " " + label + "\n").join("");
await application("http", METHODS.join(",") + "\n" + status + "ok\n");
await application("https", "ok\n");
console.log("HTTP tables, pipelining, deadlines, failure isolation and HTTPS reuse passed");
