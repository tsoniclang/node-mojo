import { createServer, Socket, connect } from "node:net";
import { stdout } from "node:process";
import { setTimeout as wait } from "node:timers/promises";

async function echo(socket: owned<Socket>): Task<void> {
    const request = await socket.read();
    if (request === null) throw new Error("empty request");
    await socket.end(move(request));
}

function cancel(socket: Socket): void {
    const pending = socket.read();
}

async function echoAfterRelease(): Task<void> {
    const server = createServer();
    const subscribed = server.onConnection(echo);
    const address = await server.listen(0, "127.0.0.1");
    try {
        const client = await connect(address.port, "127.0.0.1");
        try {
            cancel(client);
            await client.write("ok");
            const reply = await client.read();
            if (reply === null || reply.count !== 2 || reply[0] !== 111 || reply[1] !== 107) throw new Error("wrong data");
            stdout().write("echo\n");
            await client.end();
        } finally {
            client.close();
        }
    } finally {
        subscribed.close();
    }
    await server.close();
}

async function observe(task: owned<Task<void>>, done: owned<Shared<Atomic<boolean>>>): Task<void> {
    await move(task);
    done.value.store(true);
}

async function drainTcp(): Task<void> {
    const server = createServer();
    server.onConnection(async (socket: owned<Socket>): Task<void> => {
        await socket.write("a");
        if ((await socket.read()) === null) throw new Error("missing request");
        await socket.end("b");
    });
    const address = await server.listen(0, "127.0.0.1");
    const client = await connect(address.port, "127.0.0.1");
    if (((await client.readText()) ?? "") !== "a") throw new Error("first byte");
    {
        const closing = server.close();
    }
    const done = new Shared<Atomic<boolean>>(new Atomic<boolean>(false));
    const waiting = observe(server.closed(), copy(done));
    await wait(5);
    const early = done.value.load();
    await client.write("resume");
    if (((await client.readText()) ?? "") !== "b") throw new Error("last byte");
    await client.end();
    await move(waiting);
    if (early) throw new Error("TCP close before drain");
}

export async function main(): Task<void> {
    await drainTcp();
    const server = createServer();
    await server.closed();
    await server.listen(0, "127.0.0.1");
    const done = new Shared<Atomic<boolean>>(new Atomic<boolean>(false));
    const cancelled = new Shared<Atomic<boolean>>(new Atomic<boolean>(false));
    const first = observe(server.closed(), copy(done));
    {
        const abandoned = observe(server.closed(), copy(cancelled));
    }
    const second = server.closed();
    await wait(5);
    if (done.value.load() || server.address() === null) throw new Error("wait ended early");
    await server.close();
    await move(second);
    await move(first);
    await server.closed();
    if (!done.value.load() || cancelled.value.load()) throw new Error("independent waits");
    await echoAfterRelease();
}
