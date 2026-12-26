import { EventEmitter, once } from "node:events";
import { PassThrough, Transform, Readable, getDefaultHighWaterMark, setDefaultHighWaterMark } from "node:stream";
import { setImmediate as turn } from "node:timers/promises";
import { stdout } from "node:process";

async function premature(task: owned<Task<void>>): Task<void> {
    try { await move(task); }
    catch (error) {
        if (!error.message.startsWith("ERR_STREAM_PREMATURE_CLOSE:")) throw move(error);
        return;
    }
    throw new Error("pending operation succeeded");
}

async function delayed(gate: owned<Shared<EventEmitter<string>>>, data: owned<uint8[]>): Task<uint8[]> {
    const release = once(gate.value, "release");
    gate.value.emit("entered", "");
    await move(release);
    return move(data);
}

async function* chunks(): AsyncSequence<uint8[]> {
    await turn();
    const first: uint8[] = [65];
    yield move(first);
    const last: uint8[] = [];
    yield move(last);
}

async function releaseRead(): Task<void> {
    const source = Readable.from(chunks());
    { const canceled = source.read(); }
    const next = source.read();
    const chunk = await move(next);
    if (chunk === null || chunk[0] !== 65) throw new Error("lost first");
    const empty = await source.read();
    if (empty === null || empty.count !== 0) throw new Error("empty chunk");
    if ((await source.read()) !== null || (await source.read()) !== null) throw new Error("EOF");
    await source.finished();
    source.close();
}

async function backpressure(): Task<void> {
    const pass = new PassThrough();
    await pass.write("A");
    const next = pass.write("B");
    { const canceled = pass.write("discarded"); }
    const last = pass.write("C");
    const end = pass.end();
    const again = pass.end();
    const done = pass.finished();
    { const other = pass.finished(); }
    await turn();
    const a = await pass.read();
    if (a === null || a[0] !== 65) throw new Error("first");
    await move(next);
    const b = await pass.read();
    if (b === null || b[0] !== 66) throw new Error("second");
    await move(last);
    await move(end);
    await move(again);
    const c = await pass.read();
    if (c === null || c[0] !== 67) throw new Error("third");
    if ((await pass.read()) !== null || (await pass.read()) !== null) throw new Error("EOF");
    await move(done);
}

async function dropActive(): Task<void> {
    const gate = new Shared<EventEmitter<string>>(new EventEmitter<string>());
    const activeGate = copy(gate);
    const canceled = new Transform(move((data: owned<uint8[]>): Task<uint8[]> => delayed(copy(activeGate), move(data))));
    {
        const started = once(gate.value, "entered");
        const active = canceled.write("D");
        await move(started);
        if (gate.value.listenerCount("release") !== 1) throw new Error("inactive write");
    }
    if (gate.value.listenerCount("release") !== 0) throw new Error("retained transform");
    await premature(canceled.finished());
}

export async function main(): Task<void> {
    await releaseRead();
    const before = getDefaultHighWaterMark(false);
    try {
        setDefaultHighWaterMark(false, 1);
        await backpressure();
        await dropActive();
    } finally {
        setDefaultHighWaterMark(false, before);
    }
    stdout().write("reader and transform released\n");
}
