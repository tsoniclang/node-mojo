import { execFile, execFileSync } from "node:child_process";
import { open } from "node:fs/promises";
import { createReadStream, createWriteStream, WriteStreamOptions, readdirSync, StreamOptions, StatOptions, cpSync, readlinkSync, statSync, symlinkSync, writeFileSync } from "node:fs";
import { stdout } from "node:process";

function openDescriptors(path: string): uint32 {
    let count: uint32 = 0;
    for (const entry of readdirSync("/proc/self/fd")) {
        try {
            if (readlinkSync("/proc/self/fd/" + entry).endsWith("/" + path)) count += 1;
        } catch (error) {
            if (!error.message.startsWith("ENOENT:")) throw move(error);
        }
    }
    return count;
}

async function pipeEOF(path: owned<string>, automatic: boolean, positioned: boolean): Task<void> {
    let options = new StreamOptions();
    options.autoClose = automatic;
    if (positioned) options.start = 0;
    const action = positioned ? ": >\"$1\"" : "printf x >\"$1\"";
    const writer = execFile("/bin/sh", ["-c", move(action), "sh", copy(path)]);
    const stream = createReadStream(path, options);
    try {
        if (positioned) {
            try { await stream.read(); throw new Error("expected an error on " + path); }
            catch (error) { if (!error.message.startsWith("ESPIPE:")) throw move(error); }
        } else {
            const data = await stream.read();
            if (data === null || data.count !== 1 || data[0] !== 120) throw new Error("pipe data");
            if (await stream.read() !== null) throw new Error("expected EOF");
        }
        const count = openDescriptors(path);
        if (automatic ? count !== 0 : count !== 1) throw new Error("descriptor count for " + path);
    } finally { stream.close(); }
    if (openDescriptors(path) !== 0) throw new Error("descriptor after close of " + path);
    const done = await move(writer);
    if ((done.exitCode ?? -1) !== 0) throw new Error("pipe writer failed");
}

async function brokenPipe(path: owned<string>, automatic: boolean): Task<void> {
    let options = new WriteStreamOptions();
    options.autoClose = automatic;
    const input = createReadStream(path);
    const output = createWriteStream(path, options);
    try {
        await output.write("a");
        const data = await input.read();
        if (data === null || data.count !== 1 || data[0] !== 97) throw new Error("pipe input");
        if (openDescriptors(path) !== 2) throw new Error("shared descriptor");
        input.close();
        input.close();
        if (openDescriptors(path) !== 1) throw new Error("reader closed writer");
        try { await output.write("b"); throw new Error("write after reader closed"); }
        catch (error) { if (!error.message.startsWith("EPIPE:")) throw move(error); }
        const count = openDescriptors(path);
        if (automatic ? count !== 0 : count !== 1) throw new Error("writer after failure");
    } finally {
        input.close();
        output.close();
        output.close();
    }
    if (openDescriptors(path) !== 0) throw new Error("writer after close");
}

export async function main(): Task<void> {
    writeFileSync("entry", "body");
    let options = new StatOptions();
    options.throwIfNoEntry = false;
    symlinkSync("absent", "link");
    try {
        statSync("entry/child", options);
        throw new Error("accepted a regular file as a directory");
    } catch (error) {
        if (!error.message.startsWith("ENOTDIR")) throw move(error);
    }
    cpSync("link", "copy");
    if (!readlinkSync("copy").endsWith("/absent")) throw new Error("lost link target");
    const handle = await open("entry");
    try {
        const past = await handle.read(9007199254740993, 1);
        if (past.count !== 0) throw new Error("read beyond EOF");
    } finally { handle.closeSync(); }
    const made = execFileSync("/usr/bin/mkfifo", ["automatic", "manual", "failed-auto", "failed-manual", "write-auto", "write-manual"]);
    if ((made.exitCode ?? -1) !== 0) throw new Error("mkfifo failed");
    await pipeEOF("automatic", true, false);
    await pipeEOF("manual", false, false);
    await pipeEOF("failed-auto", true, true);
    await pipeEOF("failed-manual", false, true);
    await brokenPipe("write-auto", true);
    await brokenPipe("write-manual", false);
    stdout().write("native file rules\n");
}
