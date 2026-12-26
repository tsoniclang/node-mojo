// Run on an idle Linux host under the same limits and installed driver as test/support/language.mjs.
// node test/network/measure.mjs [race|speed] [path to an already built measure binary]
import { once } from "node:events";
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync } from "node:fs";
import { createServer } from "node:http";
import { connect } from "node:net";
import { spawn } from "node:child_process";
import { join, resolve } from "node:path";
import { pathToFileURL } from "node:url";
import { setTimeout as wait } from "node:timers/promises";
import { createInterface } from "node:readline";

const host = "127.0.0.1";

function nodeServer() {
    const server = createServer((request, response) => {
        const path = request.url;
        if (path === "/large") response.end(Buffer.alloc(100000000, 42));
        else if (path === "/short") response.end("Hello World!");
        else if (path === "/usage") {
            const { userCPUTime, systemCPUTime } = process.resourceUsage();
            response.end(`${userCPUTime} ${systemCPUTime}`);
        } else if (path === "/stop") {
            response.end("ok");
            server.close();
        } else if (path.startsWith("/wait/")) setTimeout(() => response.end(path), 20);
        else response.end(path);
    });
    server.listen(0, host, () => console.log(server.address().port));
}

async function installed() {
    const root = resolve(import.meta.dirname, "../..");
    const driver = process.env.TSONIC_DRIVER ?? join(root, "../tsonic-mojo/test/support/client.mjs");
    const { runClient } = await import(pathToFileURL(resolve(driver)));
    mkdirSync(join(root, ".temp"), { recursive: true });
    const folder = mkdtempSync(join(root, ".temp/measure-"));
    mkdirSync(join(folder, "src"));
    copyFileSync(join(import.meta.dirname, "measure.ts"), join(folder, "src/main.ts"));
    const result = await runClient(folder, root);
    if (!result.ok || result.code !== 0 || result.output) throw new Error(result.output + result.errors);
    console.log("Installed", result.command[0]);
    return result.command[0];
}

function request(path) {
    return "GET " + path + " HTTP/1.1\r\nHost: localhost\r\n\r\n";
}

async function* replies(socket) {
    let input = Buffer.alloc(0);
    for await (const data of socket) {
        input = input.length ? Buffer.concat([input, data]) : data;
        let end = input.indexOf("\r\n\r\n");
        while (end >= 0) {
            const head = input.toString("latin1", 0, end);
            const size = Number(head.match(/\r\ncontent-length: (\d+)/i)?.[1]);
            if (!head.startsWith("HTTP/1.1 200 ") || !Number.isInteger(size)) throw new Error(head);
            if (input.length < end + 4 + size) break;
            const result = input.toString("ascii", end + 4, end + 4 + size);
            input = input.subarray(end + 4 + size);
            yield result;
            end = input.indexOf("\r\n\r\n");
        }
    }
    if (input.length) throw new Error("partial response");
}

async function session(port) {
    const socket = connect(port, host).setNoDelay(true);
    socket.setTimeout(5000, () => socket.destroy(new Error("no progress")));
    await once(socket, "connect");
    const reader = replies(socket);
    return {
        socket,
        async cpu() {
            socket.write(request("/usage"));
            const { value } = await reader.next();
            if (!/^\d+ \d+$/.test(value)) throw new Error("Invalid usage " + value);
            const [user, system] = value.split(" ").map(Number);
            return { user, system };
        },
        async expect(expected) {
            const { value } = await reader.next();
            if (value !== expected) throw new Error("expected " + expected + ", got " + value);
        }
    };
}

async function race(port) {
    const client = await session(port);
    try {
        for (let i = 0; i < 10000; ++i) {
            const first = "/wait/" + i, next = "/now/" + i;
            client.socket.write(request(first));
            await wait(20);
            client.socket.write(request(next));
            await client.expect(first);
            await client.expect(next);
        }
        console.log("10,000 pairs of responses in order on one connection");
    } finally {
        client.socket.destroy();
    }
}

async function large(port) {
    const socket = connect(port, host);
    socket.setTimeout(5000, () => socket.destroy(new Error("no progress")));
    socket.write(request("/large"));
    let count = 0, head = "";
    try {
        for await (const chunk of socket) {
            if (!head.endsWith("\r\n\r\n")) {
                const text = head + chunk.toString("latin1");
                const start = text.indexOf("\r\n\r\n") + 4;
                if (start === 3) {
                    head = text;
                    continue;
                }
                head = text.slice(0, start);
                if (!/^HTTP\/1.1 200 /.test(head) || !/\r\ncontent-length: 100000000\r\n/i.test(head)) throw new Error(head);
                count = text.length - start;
            } else count += chunk.length;
            if (count >= 100000000) break;
        }
        if (count !== 100000000) throw new Error("wrong large body size " + count);
    } finally {
        socket.destroy();
    }
}

async function measure(clients, rounds) {
    const get = request("/short");
    await Promise.all(clients.map(async client => {
        for (let i = 0; i < rounds; ++i) {
            client.socket.write(get);
            await client.expect("Hello World!");
        }
    }));
}

function usage(pid) {
    const status = readFileSync("/proc/" + pid + "/status", "utf8");
    const thread = readFileSync("/proc/" + pid + "/schedstat", "utf8").split(" ");
    return { main: Number(thread[0]) / 1e9,
        peakKiB: Number(status.match(/VmHWM:\s+(\d+)/)[1]) };
}

async function speed(port, pid, big) {
    const control = await session(port);
    const clients = big ? [] : await Promise.all(Array.from({ length: 100 }, () => session(port)));
    if (!big) await measure(clients, 10);
    const initial = await control.cpu();
    const start = usage(pid), before = performance.now();
    try {
        if (big) await large(port);
        else await measure(clients, 500);
        const seconds = (performance.now() - before) / 1000, end = usage(pid);
        const final = await control.cpu();
        const user = (final.user - initial.user) / 1e6;
        const system = (final.system - initial.system) / 1e6;
        const cpu = user + system;
        console.log(big ? "100 MB" : "50,000 x 12 bytes", { seconds, cpu, user, system, percent: 100 * cpu / seconds,
            mainThread: end.main - start.main,
            peakKiB: end.peakKiB, requestsPerSecond: (big ? 1 : 50000) / seconds });
    } finally {
        control.socket.destroy();
        for (const client of clients) client.socket.destroy();
    }
}

async function run(command, probe) {
    const cpu = readFileSync("/proc/self/status", "utf8").match(/Cpus_allowed_list:\s+(\d+)/)[1];
    const child = spawn("taskset", ["-c", cpu, ...command], {
        env: { ...process.env, TSONIC_HTTP_LISTEN: "1" }, stdio: ["ignore", "pipe", "inherit"], timeout: 330000
    });
    const completed = once(child, "exit");
    try {
        const reader = createInterface({ input: child.stdout });
        const [line] = await Promise.race([once(reader, "line"), completed.then(() => { throw new Error("early exit"); })]);
        const port = Number(line);
        if (!port) throw new Error(line);
        await probe(port, child.pid);
        const client = await session(port);
        client.socket.write(request("/stop"));
        await client.expect("ok");
        client.socket.destroy();
        const [code] = await completed;
        if (code !== 0) throw new Error("server exit " + code);
    } finally {
        if (child.exitCode === null) child.kill();
    }
}

if (process.argv[2] === "server") nodeServer();
else if (process.platform === "darwin") {
    if (process.argv[2] !== "speed") console.log("SKIP measure/race requires Linux taskset and /proc for CPU affinity");
    if (process.argv[2] !== "race") console.log("SKIP measure/speed requires Linux taskset and /proc for CPU time");
} else {
    const app = process.argv[3] ?? await installed();
    if (process.argv[2] !== "speed") await run([app], race);
    if (process.argv[2] !== "race") {
        for (const big of [false, true]) {
            for (const command of [[process.execPath, import.meta.filename, "server"], [app]]) {
                console.log(command[0]);
                await run(command, (port, pid) => speed(port, pid, big));
            }
        }
    }
}
