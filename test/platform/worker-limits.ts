import { Worker, WorkerOptions, ResourceLimits, isMainThread } from "node:worker_threads";
import { stdout, argv, env, pid, exit, kill } from "node:process";
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { spawn } from "node:child_process";
import { schedulerWait } from "node:timers/promises";

function rejectLimits(): void {
    if (!isMainThread()) return;
    let limits = new ResourceLimits();
    limits.maxOldGenerationSizeMb = 128;
    limits.maxYoungGenerationSizeMb = 32;
    limits.codeRangeSizeMb = 32;
    limits.stackSizeMb = 4;
    let options = new WorkerOptions();
    options.resourceLimits = move(limits);
    try {
        const worker = new Worker(argv()[1], options);
        throw new Error("accepted V8 limits");
    } catch (error) {
        if (!error.message.startsWith("ERR_WORKER_UNSUPPORTED_OPERATION:")) throw move(error);
    }
    let flags = new WorkerOptions();
    flags.execArgv = ["--no-warnings"];
    flags.argv = ["grandchild"];
    try {
        const worker = new Worker(argv()[1], flags);
        throw new Error("accepted VM flag");
    } catch (error) {
        if (!error.message.startsWith("ERR_WORKER_UNSUPPORTED_OPERATION:")) throw move(error);
    }
    stdout().write("worker limits\n");
}

async function worker(file: string): Task<void> {
    const grandchild = spawn(argv()[1], ["grandchild"]);
    const status = await grandchild.wait();
    if ((status.exitCode ?? 1) !== 0) throw new Error("grandchild inherited worker identity");
    if (isMainThread() || env("TSONIC_PARENT_PID") !== null || env("TSONIC_PARENT_FD") !== null) {
        throw new Error("worker identity");
    }
    writeFileSync(file, `/proc/${pid()}/stat`);
    await schedulerWait(5000);
}

async function parent(action: string): Task<void> {
    let options = new WorkerOptions();
    options.argv = ["worker", action];
    const child = new Worker(argv()[1], options);
    for (let i = 0; i < 100; i += 1) {
        if (existsSync(action)) {
            if (child.threadId() <= 0) throw new Error("early exit");
            if (action === "killed") kill(pid(), "SIGKILL");
            exit(0);
        }
        await schedulerWait(10);
    }
    throw new Error("missing startup");
}

async function launch(action: string): Task<void> {
    const child = spawn(argv()[1], [action]);
    const status = await child.wait();
    if (action === "killed" ? (status.signal ?? "") !== "SIGKILL" : (status.exitCode ?? 1) !== 0) {
        throw new Error("parent exit");
    }
    const path = readFileSync(action, "utf8");
    for (let i = 0; i < 100; i += 1) {
        if (!existsSync(path)) return;
        try {
            if (readFileSync(path, "utf8").contains(") Z ")) return;
        } catch (error) {
            if (!existsSync(path)) return;
            throw move(error);
        }
        await schedulerWait(10);
    }
    throw new Error("worker outlived parent");
}

export async function main(): Task<void> {
    const args = argv();
    if (args.count > 2) {
        if (args[2] === "worker") await worker(args[3]);
        else if (args[2] === "grandchild") {
            if (!isMainThread()) throw new Error("wrong parent");
        } else await parent(args[2]);
        return;
    }
    rejectLimits();
    await launch("normal");
    await launch("killed");
}
