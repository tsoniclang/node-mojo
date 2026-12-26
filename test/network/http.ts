import { createServer, IncomingMessage, ServerResponse, Server, METHODS, STATUS_CODES } from "node:http";
import { connect, Socket } from "node:net";
import { EventEmitter, once } from "node:events";
import { stdout } from "node:process";
import { text } from "node:stream/consumers";
import { Duplex } from "node:stream";
import { setTimeout as wait } from "node:timers/promises";

async function serve(input: owned<IncomingMessage>, output: owned<ServerResponse>): Task<void> {
    const path = input.url ?? "";
    if (path === "/early") throw new Error("before");
    if (path === "/late") {
        await output.write("begun");
        throw new Error("after");
    }
    if (path === "/first") await wait(25);
    if (path === "/body") await input.read();
    await output.end(path);
}

async function upgrade(input: owned<IncomingMessage>, socket: owned<Duplex>, head: owned<uint8[]>): Task<void> {
    if ((string.fromBytes(head) ?? "") !== "head") throw new Error("read ahead lost");
    await socket.write("switched");
    await socket.end();
}

function get(path: string): string {
    return "GET /" + path + " HTTP/1.1\r\nHost: localhost\r\n";
}

async function raw(port: uint32, data: string): Task<string> {
    const peer = await connect(port, "127.0.0.1");
    await peer.write(data);
    return await text(move(peer));
}

async function order(server: owned<Shared<Server>>, port: uint32): Task<void> {
    server.value.setMaxRequestsPerSocket(2);
    const pair = get("first") + "\r\n" + get("second") + "\r\n" + get("third") + "\r\n";
    const reply = await raw(port, pair);
    if (!reply.contains("/firstHTTP/1.1 200 ") || !reply.endsWith("/second")) throw new Error("pipeline");
    server.value.setMaxRequestsPerSocket(0);
    const before = await raw(port, get("early") + "\r\n");
    if (!before.startsWith("HTTP/1.1 500 ") || before.contains("HTTP/1.1 200 ")) throw new Error("missing 500");
    const after = await raw(port, get("late") + "\r\n");
    if (!after.startsWith("HTTP/1.1 200 ") || after.contains("HTTP/1.1 500 ")) throw new Error("second response");
    const still = await raw(port, get("alive") + "Connection: close\r\n\r\n");
    if (!still.endsWith("/alive")) throw new Error("server stopped");
    const head = await raw(port, get("switch") + "Connection: Upgrade\r\nUpgrade: test\r\n\r\nhead");
    const plain = await raw(port, get("ordinary") + "Connection: close\r\nUpgrade: sample\r\n\r\n");
    if (!plain.endsWith("/ordinary")) throw new Error("upgrade without Connection");
    if (head !== "switched") throw new Error("upgrade");
}

async function expired(peer: owned<Socket>): Task<void> {
    const wire = await text(move(peer));
    if (wire !== "HTTP/1.1 408 Request Timeout\r\nConnection: close\r\n\r\n") throw new Error("timeout: " + wire);
}

async function later(input: owned<IncomingMessage>, output: owned<ServerResponse>): Task<void> {
    await wait(20);
    const body = await text(move(input));
    output.writeHead(200);
    if (!output.headersSent()) throw new Error("uncommitted head");
    await output.end(body);
}

async function borrowedByTask(): Task<void> {
    const holder = new Shared<Mutex<Task<void> | null>>(new Mutex<Task<void> | null>(null));
    const saved = copy(holder);
    const server = createServer(move(async (input: owned<IncomingMessage>, output: owned<ServerResponse>): Task<void> => {
        const pending = later(move(input), move(output));
        using guard = saved.value.lock();
        guard.value = move(pending);
    }));
    const address = await server.listen(0, "127.0.0.1");
    const first = "POST / HTTP/1.1\r\nHost: a\r\nConnection: close\r\nContent-Length: 9\r\n\r\n";
    const reply = await raw(address.port, first + "stillhere");
    let done: Task<void> | null = null;
    {
        using guard = holder.value.lock();
        done = replace(guard.value, null);
    }
    if (done === null) throw new Error("no pending reader");
    await move(done);
    if (!reply.endsWith("\r\n9\r\nstillhere\r\n0\r\n\r\n")) throw new Error("missing body");
    await server.close();
}

async function duringHandler(body: string): Task<void> {
    const events = new Shared<EventEmitter<string>>(new EventEmitter<string>());
    const monitor = copy(events);
    const server = createServer(move(async (input: owned<IncomingMessage>, output: owned<ServerResponse>): Task<void> => {
        const report = copy(monitor);
        const owner = copy(monitor);
        const closed = once(owner.value, "close");
        const changed = output.onClose(move((): void => { report.value.emit("close", "ok"); }));
        while ((await input.read()) !== null) {}
        owner.value.emit("ready", "ok");
        await move(closed);
        owner.value.emit("done", "ok");
        changed.close();
    }));
    const address = await server.listen(0, "127.0.0.1");
    const peer = await connect(address.port, "127.0.0.1");
    const ready = once(events.value, "ready");
    const end = once(events.value, "done");
    await peer.write("POST / HTTP/1.1\r\nHost: a\r\nConnection: close\r\nContent-Length: " + `${body.byteCount}` + "\r\n\r\n");
    if (!body.isEmpty) {
        await wait(10);
        await peer.write(body);
    }
    await move(ready);
    peer.close();
    await move(end);
    await server.close();
}

async function thrown(): Task<void> {
    const server = createServer(serve);
    const events = new Shared<EventEmitter<string>>(new EventEmitter<string>());
    const monitor = copy(events);
    server.onError(move((error: Error): void => { monitor.value.emit("error", error.message); }));
    server.onClientError((error: Error, socket: Duplex): void => { throw new Error("rejected"); });
    const address = await server.listen(0, "127.0.0.1");
    const pending = once(events.value, "error");
    const reply = await raw(address.port, "BAD\r\n\r\n");
    if (!reply.isEmpty || (await move(pending)) !== "rejected") throw new Error("client error handoff");
    await server.close();
}

async function limits(server: owned<Shared<Server>>, port: uint32): Task<void> {
    server.value.setMaxHeadersCount(1);
    const many = await raw(port, get("fields") + "X-Test: x\r\n\r\n");
    if (!many.startsWith("HTTP/1.1 431 ")) throw new Error("accepted too many fields");
    server.value.setMaxHeadersCount(0);
    let long = "abcdefgh";
    while (long.byteCount < 16384) long += long;
    const large = await raw(port, get("large") + "X-Test: " + long + "\r\n\r\n");
    if (!large.startsWith("HTTP/1.1 431 ")) throw new Error("accepted large head");
    server.value.setHeadersTimeout(1500);
    const slow = await connect(port, "127.0.0.1");
    await slow.write("G");
    await wait(1000);
    await slow.write("E");
    await wait(1000);
    try { await slow.write("T /late HTTP/1.1\r\nHost: localhost\r\n\r\n"); } catch {}
    await expired(move(slow));
    server.value.setHeadersTimeout(50);
    server.value.setRequestTimeout(100);
    const body = await connect(port, "127.0.0.1");
    await body.write("POST /body HTTP/1.1\r\nHost: localhost\r\nContent-Length: 1\r\n\r\n");
    await wait(150);
    await expired(move(body));
    server.value.setKeepAliveTimeout(50);
    const idle = await raw(port, get("idle") + "\r\n");
    if (!idle.endsWith("/idle")) throw new Error("idle");
}

async function listeners(): Task<void> {
    const events = new Shared<EventEmitter<string>>(new EventEmitter<string>());
    const server = createServer();
    const first = copy(events);
    server.onRequest(move(async (input: owned<IncomingMessage>, output: owned<ServerResponse>): Task<void> => {
        await once(first.value, "next");
        await wait(25);
        throw new Error("late");
    }));
    const second = copy(events);
    server.onRequest(move(async (input: owned<IncomingMessage>, output: owned<ServerResponse>): Task<void> => {
        if (!second.value.emit("next", "ok")) throw new Error("order");
        await output.end("two");
    }));
    const caught = copy(events);
    server.onError(move((error: Error): void => { caught.value.emit("failure", error.message); }));
    const failed = once(events.value, "failure");
    const address = await server.listen(0, "127.0.0.1");
    const reply = await raw(address.port, get("both") + "Connection: close\r\n\r\n");
    if (!reply.endsWith("two") || (await move(failed)) !== "late") throw new Error("listeners");
    await server.close();
}

export async function main(): Task<void> {
    stdout().write(METHODS().join(",") + "\n");
    const codes = STATUS_CODES();
    for (let code: uint32 = 100; code < 1000; code += 1) {
        const name = codes.get(code);
        if (name !== null) stdout().write(`${code} ${name}\n`);
    }
    const server = new Shared<Server>(createServer(serve));
    server.value.onUpgrade(upgrade);
    const address = await server.value.listen(0, "127.0.0.1");
    await order(copy(server), address.port);
    await limits(copy(server), address.port);
    await listeners();
    await borrowedByTask();
    await duringHandler("");
    await duringHandler("a");
    await thrown();
    await server.value.close();
    stdout().write("ok\n");
}
