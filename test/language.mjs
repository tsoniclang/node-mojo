// Run the reference inventory and its clients using the installed Mojo package.
import { spawnSync } from "node:child_process";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const source = resolve(process.env.NODE_JS ?? join(root, "../node-js"));
const env = { ...process.env, TSONIC_PROVIDER: root,
    TSONIC_DRIVER: resolve(process.env.TSONIC_DRIVER ?? join(root, "../tsonic-mojo/test/support/client.mjs")) };
for (const script of ["scope", "run"]) {
    const result = spawnSync(process.execPath, [join(source, "test", script + ".mjs"), ...process.argv.slice(2)],
        { env, timeout: 3600000, maxBuffer: 16 * 1024 * 1024, encoding: "utf8" });
    if (result.error) throw result.error;
    process.stdout.write(result.stdout);
    process.stderr.write(result.stderr);
    if (result.status !== 0) process.exitCode = 1;
}
