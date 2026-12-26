import { once, on } from "../events";
import { Delivery } from "./state";
import { Reader, CLOSE_MESSAGE } from "./engine";
import { invokeLater } from "./platform";
import { Input } from "./input";

class Answer {
    readonly callback: (answer: string) => void;

    constructor(callback: owned<(answer: string) => void>) {
        this.callback = move(callback);
    }
}

class LineGuard {
    readonly handle: InterfaceHandle;

    constructor(handle: owned<InterfaceHandle>) {
        this.handle = move(handle);
    }

    @drop
    release(this: mut<LineGuard>): void {
        try {
            this.handle.input.value.reader.value.endIteration();
            this.handle.pause();
        } catch {
        }
    }
}

export class InterfaceHandle implements Copyable {
    readonly input: Shared<Input>;

    constructor(reader: owned<Reader>) {
        this.input = new Shared<Input>(new Input(move(reader)));
    }

    askCallback(query: string, callback: owned<(answer: string) => void>): void {
        this.input.value.reader.value.checkOpen();
        const slot = new Shared<Answer>(new Answer(move(callback)));
        this.input.value.reader.value.events.once("line", move((event: Shared<Delivery>): void => {
            if (event.value.lines.count !== 0) {
                const current = copy(slot);
                invokeLater(move((text: string): void => {
                    current.value.callback(text);
                }), event.value.lines[0]);
            }
        }));
        this.query(query);
    }

    askTask(query: string): Task<string> {
        return question(copy(this), copy(query));
    }

    query(query: string): void {
        const editor = this.input.value.reader.value.editor;
        const prior = editor.getPrompt();
        editor.setPrompt(query);
        try {
            this.prompt(false);
        } finally {
            editor.setPrompt(prior);
        }
    }

    close(): void {
        this.input.value.reader.value.finish(CLOSE_MESSAGE);
        this.pause();
    }

    getPrompt(): string {
        return this.input.value.reader.value.editor.getPrompt();
    }

    isClosed(): boolean {
        return this.input.value.reader.value.ended.value.load();
    }

    lines(): AsyncSequence<string> {
        this.input.value.reader.value.checkOpen();
        if (this.input.value.reader.value.iterating.load()) {
            throw new Error("ERR_INVALID_STATE: A lines sequence is already active");
        }
        this.input.value.reader.value.iterating.store(true);
        const guard = new LineGuard(copy(this));
        const events = on(this.input.value.reader.value.events, "line");
        this.resume();
        return lineSequence(move(guard), move(events));
    }

    pause(): void { this.input.value.pause(); }

    prompt(preserveCursor: boolean): void {
        if (this.isClosed()) return;
        this.input.value.reader.value.editor.prompt(preserveCursor);
        this.input.value.reader.value.render();
        this.resume();
    }

    resume(): void { this.input.value.resume(); }

    setPrompt(text: string): void {
        this.input.value.reader.value.editor.setPrompt(text);
    }

    write(data: string): void {
        this.input.value.reader.value.checkOpen();
        const lines = this.input.value.reader.value.editor.write(data);
        this.input.value.reader.value.deliver(move(lines));
        if (this.input.value.reader.value.events.listenerCount("line") === 0) this.pause();
        else this.resume();
    }
}

async function question(handle: owned<InterfaceHandle>, query: owned<string>): Task<string> {
    handle.input.value.reader.value.checkOpen();
    try {
        const answer = once(handle.input.value.reader.value.events, "line");
        handle.query(query);
        const event = await move(answer);
        const error = event.value.error;
        if (error !== null) throw new Error(error);
        if (event.value.lines.count === 0) throw new Error(CLOSE_MESSAGE);
        return event.value.lines[0];
    } finally {
        if (handle.input.value.reader.value.events.listenerCount("line") === 0) handle.pause();
    }
}

async function* lineSequence(
    guard: owned<LineGuard>,
    events: owned<AsyncSequence<Shared<Delivery>>>
): AsyncSequence<string> {
    for await (const event of move(events)) {
        const error = event.value.error;
        if (error !== null) throw new Error(error);
        const count = event.value.lines.count;
        if (count === 0) return;
        guard.handle.input.value.reader.value.taken(count);
        for (let i: uint32 = 0; i < count; i += 1) {
            yield event.value.lines[i];
        }
    }
}
