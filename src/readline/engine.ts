import type { ReadableSource } from "../stream/contracts";
import { EventEmitter } from "../events";
import { Delivery, Writer, send } from "./state";
import { Editor } from "./platform";

export { Writer } from "./state";

export const CLOSE_MESSAGE: string = "ERR_USE_AFTER_CLOSE: readline was closed";

export class Reader {
    private readonly input: origins<ReadableSource, input>;
    private readonly output: Shared<Writer> | null;
    readonly editor: Editor;
    readonly events: EventEmitter<Delivery>;
    readonly reading: Atomic<boolean>;
    readonly iterating: Atomic<boolean>;
    readonly ended: Shared<Atomic<boolean>>;

    constructor(input: owned<ReadableSource>, output: owned<Shared<Writer> | null>, editor: Editor) {
        this.input = move(input);
        this.output = move(output);
        this.editor = editor;
        this.events = new EventEmitter<Delivery>();
        this.reading = new Atomic<boolean>(false);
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

    deliver(lines: string[]): void {
        this.render();
        for (let i: uint32 = 0; i < lines.count; i += 1) {
            this.events.emit("line", new Delivery(lines[i], null));
        }
        if (this.editor.closed()) this.finish(null);
    }

    finish(error: string | null): void {
        if (this.ended.value.load()) return;
        this.ended.value.store(true);
        this.editor.close();
        this.events.emit("line", new Delivery(null, error));
    }
}

// The task holds only the reader. Its owner can cancel it on pause or drop.
export async function pump(reader: owned<Shared<Reader>>): Task<void> {
    try {
        while (!reader.value.ended.value.load() && reader.value.events.listenerCount("line") > 0) {
            const chunk = await reader.value.read();
            if (reader.value.ended.value.load()) return;
            const lines = reader.value.editor.read(move(chunk));
            reader.value.deliver(lines);
        }
    } catch (error) {
        reader.value.finish(error.message);
    } finally {
        reader.value.reading.store(false);
    }
}
