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
    if (head !== "switched") throw new Error("upgrade");
}

async function closed(peer: Socket): Task<void> {
    try {
        if ((await peer.read()) !== null) throw new Error("unexpected response");
    } catch (error) {
        // Linux also returns ENOTCONN on automatic shutdown after the late write.
        if (!error.message.startsWith("ECONNRESET:") && !error.message.startsWith("ENOTCONN:")) throw move(error);
    }
}

async function limits(server: owned<Shared<Server>>, port: uint32): Task<void> {
    server.value.setMaxHeadersCount(1);
    const many = await raw(port, get("fields") + "X-Test: x\r\n\r\n");
    if (many !== "") throw new Error("accepted too many fields");
    server.value.setMaxHeadersCount(0);
    let long = "abcdefgh";
    while (long.byteCount < 16384) long += long;
    const large = await raw(port, get("large") + "X-Test: " + long + "\r\n\r\n");
    if (large !== "") throw new Error("accepted large head");
    server.value.setHeadersTimeout(1500);
    const slow = await connect(port, "127.0.0.1");
    await slow.write("G");
    await wait(1000);
    await slow.write("E");
    await wait(1000);
    try { await slow.write("T /late HTTP/1.1\r\nHost: localhost\r\n\r\n"); } catch {}
    await closed(slow);
    server.value.setHeadersTimeout(50);
    server.value.setRequestTimeout(100);
    const body = await connect(port, "127.0.0.1");
    await body.write("POST /body HTTP/1.1\r\nHost: localhost\r\nContent-Length: 1\r\n\r\n");
    await wait(150);
    await closed(body);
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
    await server.value.close();
    stdout().write("ok\n");
}
