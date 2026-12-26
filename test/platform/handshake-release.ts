import { connect, ConnectOptions } from "node:tls";
import { createServer, Socket } from "node:net";
import { EventEmitter, once } from "node:events";
import { stdout } from "node:process";

async function abandon(port: uint32, first: owned<Task<string>>): Task<void> {
    const pending = connect(new ConnectOptions("127.0.0.1", port));
    const started = await move(first);
    if (started !== "started") {
        throw new Error("expected started");
    }
}

export async function main(): Task<void> {
    const events = new Shared<EventEmitter<string>>(new EventEmitter<string>());
    const notify = copy(events);
    const server = createServer();
    const listener = server.onConnection(move(async (socket: owned<Socket>): Task<void> => {
        const signal = copy(notify);
        let announced = false;
        try {
            while (true) {
                const chunk = await socket.read();
                if (chunk === null) break;
                if (chunk.count > 0 && !announced) {
                    announced = true;
                    signal.value.emit("ready", "started");
                }
            }
            signal.value.emit("ended", "closed");
        } catch (error) {
            if (error.message.startsWith("ECONNRESET:")) {
                signal.value.emit("ended", "closed");
            } else {
                throw move(error);
            }
        } finally {
            socket.close();
        }
    }));
    const addr = await server.listen(0, "127.0.0.1");
    const ready = once(events.value, "ready");
    const ended = once(events.value, "ended");
    await abandon(addr.port, move(ready));
    const closed = await move(ended);
    if (closed !== "closed") {
        throw new Error("expected closed");
    }
    listener.close();
    await server.close();
    stdout().write("tls-handshake ok\n");
}
