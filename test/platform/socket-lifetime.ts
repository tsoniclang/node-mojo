import { Socket, createServer, connect } from "node:net";
import { EventEmitter, once } from "node:events";
import { stdout } from "node:process";
import { setImmediate as turn } from "node:timers/promises";

class Count {
    private readonly releases: Shared<Atomic<uint32>>;

    constructor(releases: Shared<Atomic<uint32>>) {
        this.releases = copy(releases);
    }

    touch(): void {}

    @drop
    release(this: mut<Count>): void {
        this.releases.value.store(this.releases.value.load() + 1);
    }
}

async function start(releases: Shared<Atomic<uint32>>, completed: Shared<Atomic<boolean>>): Task<Socket> {
    const server = createServer();
    const token = new Count(releases);
    const ended = copy(completed);
    const events = new Shared<EventEmitter<string>>(new EventEmitter<string>());
    const ready = once(events.value, "reading");
    server.onConnection(move(async (socket: owned<Socket>): Task<void> => {
        token.touch();
        const finished = copy(ended);
        events.value.emit("reading", "ready");
        const byte = await socket.read();
        if (byte === null || byte.count !== 1) throw new Error("expected byte");
        await socket.end(move(byte));
        finished.value.store(true);
    }));
    const address = await server.listen(0, "127.0.0.1");
    const client = await connect(address.port, "127.0.0.1");
    await move(ready);
    return move(client);
}

export async function main(): Task<void> {
    const releases = new Shared<Atomic<uint32>>(new Atomic<uint32>(0));
    const completed = new Shared<Atomic<boolean>>(new Atomic<boolean>(false));
    const client = await start(releases, completed);
    await turn();
    await turn();
    if (completed.value.load()) throw new Error("handler ended early");
    await client.write("x");
    const reply = await client.read();
    if (reply === null || reply.count !== 1 || reply[0] !== 120) throw new Error("echo");
    await client.end();
    if ((await client.read()) !== null) throw new Error("server still connected");
    if (!completed.value.load()) throw new Error("handler not finished");
    if (releases.value.load() !== 1) throw new Error("listener release count");
    client.close();
    stdout().write("ok\n");
}
