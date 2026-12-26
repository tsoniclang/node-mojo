import { EventEmitter, once } from "node:events";
import { stdout } from "node:process";

function cancel(emitter: EventEmitter<string>): void {
    const unused = once(emitter, "word");
    if (emitter.listenerCount("word") !== 1) throw new Error("registration");
}

export async function main(): Task<void> {
    const emitter = new EventEmitter<string>();
    cancel(emitter);
    if (emitter.listenerCount("word") !== 0) throw new Error("cancelled task retained");
    stdout().write("released\n");
}
