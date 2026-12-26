import type { ReadableSource } from "../stream/contracts";
import { EventEmitter } from "../events";
import { Wake } from "../events/wake";
import { Delivery, Writer, send } from "./state";
import { Editor } from "./platform";

export { Writer } from "./state";

export const CLOSE_MESSAGE: string = "ERR_USE_AFTER_CLOSE: readline was closed";

const HIGH_WATER: uint64 = 1024;

export class Reader {
    private readonly input: origins<ReadableSource, input>;
    private readonly output: Shared<Writer> | null;
    readonly editor: Editor;
    readonly events: EventEmitter<Shared<Delivery>>;
    readonly paused: Atomic<boolean>;
    readonly reading: Atomic<boolean>;
    private readonly queued: Atomic<uint64>;
    readonly drained: Wake;
    readonly iterating: Atomic<boolean>;
    readonly ended: Shared<Atomic<boolean>>;

    constructor(input: owned<ReadableSource>, output: owned<Shared<Writer> | null>, editor: Editor) {
        this.input = move(input);
        this.output = move(output);
        this.editor = editor;
        this.events = new EventEmitter<Shared<Delivery>>();
        this.paused = new Atomic<boolean>(false);
        this.reading = new Atomic<boolean>(false);
        this.queued = new Atomic<uint64>(0);
        this.drained = new Wake();
        this.iterating = new Atomic<boolean>(false);
        this.ended = new Shared<Atomic<boolean>>(new Atomic<boolean>(false));
    }

    @drop
    release(this: mut<Reader>): void {
        this.ended.value.store(true);
        this.editor.close();
    }

    read(): Task<uint8[] | null> {
        return this.input.read();
    }

    checkOpen(): void {
        if (this.ended.value.load()) throw new Error(CLOSE_MESSAGE);
    }

    render(): void {
        const text = this.editor.output();
        const output = copy(this.output);
        if (output !== null) send(move(output), move(text), this.ended);
    }

    deliver(lines: owned<string[]>): void {
        this.render();
        if (lines.count !== 0) {
            if (this.iterating.load()) this.queued.store(this.queued.load() + uint64(lines.count));
            this.events.emit("line", new Shared<Delivery>(new Delivery(move(lines), null)));
        }
        if (this.editor.closed()) this.finish(null);
    }

    full(): boolean {
        return this.queued.load() >= HIGH_WATER;
    }

    taken(count: uint32): void {
        const prior = this.queued.load();
        this.queued.store(prior - uint64(count));
        if (prior >= HIGH_WATER && !this.full()) this.drained.wake();
    }

    endIteration(): void {
        this.iterating.store(false);
        this.queued.store(0);
    }

    finish(error: string | null): void {
        if (this.ended.value.load()) return;
        this.ended.value.store(true);
        this.editor.close();
        this.drained.wake();
        this.events.emit("line", new Shared<Delivery>(new Delivery([], error)));
    }
}

// The task holds only the reader so the input owner can pause or close it.
export async function pump(reader: owned<Shared<Reader>>): Task<void> {
    try {
        while (!reader.value.ended.value.load() && reader.value.events.listenerCount("line") > 0) {
            if (reader.value.paused.load() || reader.value.full()) {
                await reader.value.drained.wait();
                continue;
            }
            const chunk = await reader.value.read();
            while (reader.value.paused.load() && !reader.value.ended.value.load()) {
                await reader.value.drained.wait();
            }
            if (reader.value.ended.value.load()) return;
            const lines = reader.value.editor.read(move(chunk));
            reader.value.deliver(move(lines));
        }
    } catch (error) {
        reader.value.finish(error.message);
    } finally {
        reader.value.reading.store(false);
    }
}
