import { createServer, IncomingMessage, ServerResponse } from "node:http";
import { once, EventEmitter } from "node:events";
import { env, stdout, resourceUsage } from "node:process";
import { setTimeout as wait } from "node:timers/promises";
import { Buffer } from "node:buffer";

async function answer(input: owned<IncomingMessage>, output: owned<ServerResponse>): Task<void> {
    const path = input.url ?? "";
    if (path === "/large") {
        await output.end(Buffer.alloc(100000000, 42));
    } else if (path === "/usage") {
        const usage = resourceUsage();
        await output.end(`${usage.userCPUTime} ${usage.systemCPUTime}`);
    } else if (path === "/short") {
        await output.end("Hello World!");
    } else {
        if (path.startsWith("/wait/")) await wait(20);
        await output.end(path);
    }
}

export async function main(): Task<void> {
    if (env("TSONIC_HTTP_LISTEN") === null) return;
    const signal = new Shared<EventEmitter<string>>(new EventEmitter<string>());
    const stop = copy(signal);
    const server = createServer(move(async (input: owned<IncomingMessage>, output: owned<ServerResponse>): Task<void> => {
        if ((input.url ?? "") === "/stop") {
            const publish = copy(stop);
            await output.end("ok");
            publish.value.emit("stop", "ok");
        } else {
            await answer(move(input), move(output));
        }
    }));
    const done = once(signal.value, "stop");
    const address = await server.listen(0, "127.0.0.1");
    stdout().write(`${address.port}\n`);
    await move(done);
    await server.close();
}
