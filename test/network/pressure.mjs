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

for (const [name, limit] of [["ipv4", "RestrictAddressFamilies=~AF_INET6"], ["files", "LimitNOFILE=32"]]) {
    const test = spawnSync("systemd-run", [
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

if (!process.exitCode) console.log("Socket half-close, IPv4 fallback and descriptor recovery passed");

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
