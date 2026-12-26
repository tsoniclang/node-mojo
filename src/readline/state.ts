import type { WritableSink } from "../stream/contracts";
import { isPrematureClose, destroyedMessage } from "../stream/state";
import { observeTask, reportUncaught } from "./platform";

export class Delivery implements Copyable {
    readonly line: string | null;
    readonly error: string | null;

    constructor(line: string | null, error: string | null) {
        this.line = copy(line);
        this.error = copy(error);
    }
}

class OutputQueue {
    entries: string[];
    active: boolean;

    constructor() {
        this.entries = [];
        this.active = false;
    }
}

// Rendering is synchronous. A sink may still be writing the previous prompt.
export class Writer {
    readonly sink: origins<WritableSink, sink>;
    readonly queue: Shared<Mutex<OutputQueue>>;

    constructor(sink: owned<WritableSink>) {
        this.sink = move(sink);
        this.queue = new Shared<Mutex<OutputQueue>>(new Mutex<OutputQueue>(new OutputQueue()));
    }
}

export function send(writer: owned<Shared<Writer>>, text: owned<string>, ended: Shared<Atomic<boolean>>): void {
    if (text.isEmpty) return;
    const queue = copy(writer.value.queue);
    {
        using guard = queue.value.lock();
        guard.value.entries.add(move(text));
        if (guard.value.active) return;
        guard.value.active = true;
    }
    const finished = copy(ended);
    const task = flush(move(writer));
    observeTask(move(task), move((error: Error): void => {
        {
            using guard = queue.value.lock();
            guard.value.entries.clear();
            guard.value.active = false;
        }
        if (finished.value.load() && (isPrematureClose(error.message) || error.message === destroyedMessage())) return;
        reportUncaught(error.message);
    }));
}

async function flush(writer: owned<Shared<Writer>>): Task<void> {
    while (true) {
        let text = "";
        {
            using guard = writer.value.queue.value.lock();
            if (guard.value.entries.count === 0) {
                guard.value.active = false;
                return;
            }
            text = guard.value.entries.join("");
            guard.value.entries.clear();
        }
        await writer.value.sink.write(text.toBytes());
    }
}
