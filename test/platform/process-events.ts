import {
    emitWarning, onBeforeExit, onExit, onUncaughtException, onWarning, setExitCode, stdout
} from "node:process";
import { EventSubscription } from "node:events";

class Pending {
    current: EventSubscription | null;
    later: EventSubscription | null;

    constructor() {
        this.current = null;
        this.later = null;
    }
}

function warningListeners(): void {
    const slots = new Shared<Mutex<Pending>>(new Mutex<Pending>(new Pending()));
    const links = copy(slots);
    const first = onWarning(move((value: Error, name: string, code: string | null, detail: string | null): void => {
        stdout().write("first " + value.message + "\n");
        let current: EventSubscription | null = null;
        let later: EventSubscription | null = null;
        {
            using guard = links.value.lock();
            current = replace(guard.value.current, null);
            later = replace(guard.value.later, null);
        }
        if (current !== null) {
            current.close();
            current.close();
        }
        if (later !== null) later.close();
        onWarning((next: Error, type: string, key: string | null, info: string | null): void => {
            stdout().write("next " + next.message + "\n");
        });
        stdout().write("removed\n");
        emitWarning("c");
        throw new Error("warning listener");
    }));
    const last = onWarning((value: Error, name: string, code: string | null, detail: string | null): void => {
        throw new Error("A removed listener ran");
    });
    using guard = slots.value.lock();
    guard.value.current = move(first);
    guard.value.later = move(last);
}

export function main(): void {
    warningListeners();
    onUncaughtException((message: string, code: string): void => {
        stdout().write("caught " + message + "\n");
    });
    onBeforeExit((code: int32): void => {
        stdout().write(`before ${code}\n`);
        setExitCode(7);
    });
    onExit((code: int32): void => {
        stdout().write(`exit ${code}\n`);
        setExitCode(0);
    });
    emitWarning("a");
    emitWarning("b");
    throw new Error("main");
}
