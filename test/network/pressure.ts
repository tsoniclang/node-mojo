import { Buffer } from "node:buffer";
import { connect, createServer, Socket } from "node:net";
import { env, platform, stdout } from "node:process";
import { FileHandle, openSync } from "node:fs";
import { setTimeout as wait } from "node:timers/promises";

async function collect(socket: owned<Socket>, total: owned<Shared<Atomic<uint32>>>): Task<void> {
    await socket.end();
    await wait(50);
    while (true) {
        const part = await socket.read();
        if (part === null) break;
        total.value.store(total.value.load() + part.count);
    }
    await socket.finished();
}

async function crossing(): Task<void> {
    const size: uint32 = 50000000;
    const total = new Shared<Atomic<uint32>>(new Atomic<uint32>(0));
    const received = copy(total);
    const server = createServer(move(async (socket: owned<Socket>): Task<void> => {
        await collect(move(socket), copy(received));
    }));
    const address = await server.listen(0, "127.0.0.1");
    const client = await connect(address.port, "127.0.0.1");
    const output = client.end(Buffer.alloc(size, 42));
    if ((await client.read()) !== null) throw new Error("expected EOF");
    await move(output);
    await client.finished();
    await server.close();
    if (total.value.load() !== size) throw new Error("short final write");
}

async function reply(socket: owned<Socket>): Task<void> {
    await socket.end("ok");
}

async function request(port: uint32): Task<void> {
    const client = await connect(port, "127.0.0.1");
    if (((await client.readText()) ?? "") !== "ok") throw new Error("missing reply");
    client.close();
}

// Leave one descriptor for the outgoing connection. The queued peer then
// needs a descriptor for accept. The listener must report EMFILE and retry.
async function shortage(): Task<void> {
    const failures = new Shared<Atomic<uint32>>(new Atomic<uint32>(0));
    const called = copy(failures);
    const server = createServer(reply);
    server.onError(move((error: Error): void => {
        if (error.message.startsWith("EMFILE:")) called.value.store(called.value.load() + 1);
    }));
    const address = await server.listen(0, "127.0.0.1");
    let files: FileHandle[] = [];
    try {
        while (files.count < 64) files.add(openSync("/dev/null"));
        throw new Error("expected a restricted descriptor limit");
    } catch (error) {
        if (!error.message.startsWith("EMFILE:")) throw move(error);
    }
    const last = files.pop();
    if (last === null) throw new Error("no descriptors");
    last.closeSync();
    const first = await connect(address.port, "127.0.0.1");
    while (failures.value.load() === 0) await wait(1);
    for (const file of files) file.closeSync();
    const result = await first.readText();
    if (platform() === "darwin") {
        if (result !== null) throw new Error("expected EOF after EMFILE");
    } else if ((result ?? "") !== "ok") throw new Error("lost client");
    first.close();
    await request(address.port);
    if (failures.value.load() !== 1) throw new Error("accept did not back off");
    await server.close();
}

async function ipv4(): Task<void> {
    const server = createServer(reply);
    const address = await server.listen(0);
    if (address.address !== "0.0.0.0") throw new Error("IPv4 fallback");
    await request(address.port);
    await server.close();
}

function fail(): Task<void> {
    throw new Error("socket timer failed");
}

async function location(replaceError: boolean): Task<void> {
    const server = createServer(reply);
    const address = await server.listen(0, "127.0.0.1");
    const client = await connect(address.port, "127.0.0.1");
    if (replaceError) {
        client.onError((error: Error): void => {
            throw new Error("socket error listener failed");
        });
    }
    client.onTimeout(fail);
    client.setTimeout(5);
    await wait(500);
    client.close();
    await server.close();
    throw new Error("missing listener failure");
}

export async function main(): Task<void> {
    const mode = env("TSONIC_LISTEN_CASE") ?? "";
    if (mode === "files") await shortage();
    else if (mode === "ipv4") await ipv4();
    else if (mode === "timer" || mode === "error") await location(mode === "error");
    else await crossing();
    stdout().write("ok\n");
}
