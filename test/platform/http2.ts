import { createServer as createPeer, Socket } from "node:net";
import { connect, createServer, ServerHttp2Stream } from "node:http2";
import { Headers } from "node:http";
import { EventEmitter, once } from "node:events";
import { stdout } from "node:process";

async function abandon(port: uint32, first: owned<Task<string>>): Task<void> {
    const pending = connect(`http://127.0.0.1:${port}`);
    const started = await move(first);
    if (started !== "started") throw new Error("started");
}

async function handshake(): Task<void> {
    const events = new Shared<EventEmitter<string>>(new EventEmitter<string>());
    const notify = copy(events);
    const server = createPeer();
    const listener = server.onConnection(move(async (socket: owned<Socket>): Task<void> => {
        const signal = copy(notify);
        let started = false;
        try {
            while (true) {
                const chunk = await socket.read();
                if (chunk === null) break;
                if (chunk.count > 0 && !started) {
                    started = true;
                    signal.value.emit("ready", "started");
                }
            }
        } catch (error) {
            if (!error.message.startsWith("ECONNRESET:")) {
                throw move(error);
            }
        }
        signal.value.emit("ended", "closed");
        socket.close();
    }));

    const address = await server.listen(0, "127.0.0.1");
    const ready = once(events.value, "ready");
    const ended = once(events.value, "ended");
    await abandon(address.port, move(ready));
    const endedText = await move(ended);
    if (endedText !== "closed") throw new Error("ended");
    listener.close();
    await server.close();
}

async function reply(stream: owned<ServerHttp2Stream>, headers: owned<Headers>): Task<void> {
    let response = new Headers();
    response.set(":status", "204");
    stream.respond(response, true);
}

export async function main(): Task<void> {
    await handshake();
    const server = createServer();
    const listener = server.onStream(reply);
    const address = await server.listen(0, "127.0.0.1");
    const closed = server.closed();
    { const abandoned = server.closed(); }
    const session = await connect(`http://127.0.0.1:${address.port}`);
    {
        let headers = new Headers();
        headers.set(":method", "GET");
        headers.set(":path", "/");
        const first = session.request(headers);
        const live = first.responseHeaders();
        { const abandoned = first.responseHeaders(); }
        const response = await move(live);
        if ((response.get(":status") ?? "") !== "204") throw new Error("lost response");
        if (await first.read() !== null) throw new Error("unexpected bytes");
    }
    await session.close();
    listener.close();
    await server.close();
    await move(closed);
    stdout().write("http2 drop ok\n");
}
