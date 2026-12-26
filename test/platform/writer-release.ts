import { EventEmitter, once } from "node:events";
import { Writable, WritableSink, Transform } from "node:stream";
import { setImmediate as turn } from "node:timers/promises";
import { stdout } from "node:process";

class Blocked implements WritableSink {
    private readonly gate: Shared<EventEmitter<string>>;

    constructor(gate: owned<Shared<EventEmitter<string>>>) {
        this.gate = move(gate);
    }

    async write(data: owned<uint8[]>): Task<void> {
        const gate = copy(this.gate);
        const release = once(gate.value, "release");
        gate.value.emit("entered", "");
        await move(release);
        throw new Error("canceled write resumed");
    }

    async end(): Task<void> {}
    close(): void {}
}

class Delayed implements WritableSink {
    async write(data: owned<uint8[]>): Task<void> {
        await turn();
        if (data.count !== 1) throw new Error("bad chunk");
        if (data[0] === 88) throw new Error("sink failed");
        stdout().write("data\n");
    }

    async end(): Task<void> {
        await turn();
        stdout().write("end\n");
    }

    close(): void {}
}

async function failing(pending: owned<Task<void>>, expected: string): Task<void> {
    try { await move(pending); }
    catch (error) {
        if (!error.message.startsWith(expected)) throw move(error);
        return;
    }
    throw new Error("expected " + expected);
}

async function delayed(data: owned<uint8[]>): Task<uint8[]> {
    await turn();
    return move(data);
}

async function queuedEnd(): Task<void> {
    const writer = new Writable(new Delayed());
    const first = writer.write("A");
    { const queued = writer.end(); }
    if (!writer.writableEnded()) throw new Error("end not requested");
    await failing(writer.end(), "ERR_STREAM_PREMATURE_CLOSE");
    await failing(move(first), "ERR_STREAM_PREMATURE_CLOSE");
    await failing(writer.finished(), "ERR_STREAM_PREMATURE_CLOSE");

    const stage = new Transform((data: owned<uint8[]>): Task<uint8[]> => delayed(move(data)));
    const active = stage.write("B");
    { const queued = stage.end(); }
    await failing(stage.end(), "ERR_STREAM_PREMATURE_CLOSE");
    await failing(move(active), "ERR_STREAM_PREMATURE_CLOSE");
    await failing(stage.finished(), "ERR_STREAM_PREMATURE_CLOSE");
}

async function dropActive(): Task<void> {
    const gate = new Shared<EventEmitter<string>>(new EventEmitter<string>());
    const dropped = new Writable(new Blocked(copy(gate)));
    {
        const started = once(gate.value, "entered");
        const active = dropped.write("Y");
        await move(started);
        if (gate.value.listenerCount("release") !== 1) throw new Error("inactive sink");
    }
    if (gate.value.listenerCount("release") !== 0) throw new Error("retained sink");
    await failing(dropped.finished(), "ERR_STREAM_PREMATURE_CLOSE");
}

export async function main(): Task<void> {
    const writer = new Writable(new Delayed());
    const first = writer.write("A");
    { const dropped = writer.write("B"); }
    const second = writer.write("C");
    const end = writer.end();
    const joined = writer.end();
    const finished = writer.finished();
    { const canceled = writer.finished(); }
    if (!writer.writableEnded()) throw new Error("end requested");
    await move(first);
    await move(second);
    await move(end);
    await move(joined);
    await move(finished);
    await queuedEnd();
    await dropActive();
    stdout().write("writer released\n");
}
