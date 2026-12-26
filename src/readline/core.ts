import { once, on } from "../events";
import { Delivery } from "./state";
import { Reader, CLOSE_MESSAGE, pump } from "./engine";
import { invokeLater } from "./platform";

class InputTask {
    current: Task<void> | null;

    constructor() {
        this.current = null;
    }
}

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
            this.handle.reader.value.iterating.store(false);
            this.handle.pause();
        } catch {
        }
    }
}

export class InterfaceHandle implements Copyable {
    readonly reader: Shared<Reader>;
    private readonly input: Shared<Mutex<InputTask>>;

    constructor(reader: owned<Reader>) {
        this.reader = new Shared<Reader>(move(reader));
        this.input = new Shared<Mutex<InputTask>>(new Mutex<InputTask>(new InputTask()));
    }

    askCallback(query: string, callback: owned<(answer: string) => void>): void {
        this.reader.value.checkOpen();
        const slot = new Shared<Answer>(new Answer(move(callback)));
        this.reader.value.events.once("line", move((event: Delivery): void => {
            const line = event.line;
            if (line !== null) {
                const current = copy(slot);
                invokeLater(move((text: string): void => {
                    current.value.callback(text);
                }), line);
            }
        }));
        this.query(query);
    }

    askTask(query: string): Task<string> {
        return question(copy(this), copy(query));
    }

    query(query: string): void {
        const editor = this.reader.value.editor;
        const prior = editor.getPrompt();
        editor.setPrompt(query);
        try {
            this.prompt(false);
        } finally {
            editor.setPrompt(prior);
        }
    }

    close(): void {
        this.reader.value.finish(CLOSE_MESSAGE);
        this.pause();
    }

    getPrompt(): string {
        return this.reader.value.editor.getPrompt();
    }

    isClosed(): boolean {
        return this.reader.value.ended.value.load();
    }

    lines(): AsyncSequence<string> {
        this.reader.value.checkOpen();
        if (this.reader.value.iterating.load()) {
            throw new Error("ERR_INVALID_STATE: A lines sequence is already active");
        }
        this.reader.value.iterating.store(true);
        const guard = new LineGuard(copy(this));
        const events = on(this.reader.value.events, "line");
        this.resume();
        return lineSequence(move(guard), move(events));
    }

    pause(): void {
        let task: Task<void> | null = null;
        {
            using guard = this.input.value.lock();
            task = replace(guard.value.current, null);
        }
        task = null;
        this.reader.value.reading.store(false);
    }

    prompt(preserveCursor: boolean): void {
        if (this.isClosed()) return;
        this.reader.value.editor.prompt(preserveCursor);
        this.reader.value.render();
        this.resume();
    }

    resume(): void {
        if (this.isClosed() || this.reader.value.reading.load()) return;
        this.reader.value.reading.store(true);
        const task = pump(copy(this.reader));
        using guard = this.input.value.lock();
        guard.value.current = move(task);
    }

    setPrompt(text: string): void {
        this.reader.value.editor.setPrompt(text);
    }

    write(data: string): void {
        this.reader.value.checkOpen();
        const lines = this.reader.value.editor.write(data);
        this.reader.value.deliver(lines);
        if (this.reader.value.events.listenerCount("line") === 0) this.pause();
        else this.resume();
    }
}

async function question(handle: owned<InterfaceHandle>, query: owned<string>): Task<string> {
    handle.reader.value.checkOpen();
    try {
        const answer = once(handle.reader.value.events, "line");
        handle.query(query);
        const event = await move(answer);
        const error = event.error;
        if (error !== null) throw new Error(error);
        const line = event.line;
        if (line === null) throw new Error(CLOSE_MESSAGE);
        return line;
    } finally {
        if (handle.reader.value.events.listenerCount("line") === 0) handle.pause();
    }
}

async function* lineSequence(
    guard: owned<LineGuard>,
    events: owned<AsyncSequence<Delivery>>
): AsyncSequence<string> {
    for await (const event of move(events)) {
        const error = event.error;
        if (error !== null) throw new Error(error);
        const line = event.line;
        if (line === null) return;
        yield line;
    }
}
