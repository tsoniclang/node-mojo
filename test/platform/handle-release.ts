import { FileHandle, OpenOptions, writeFileSync, unlinkSync } from "node:fs";
import { open } from "node:fs/promises";
import { stdout } from "node:process";

function abandonClose(handle: FileHandle): void {
    const unused = handle.close();
}

export async function main(): Task<void> {
    const path = "test-handle-2.txt";
    try {
        writeFileSync(path, "abcd");
        const droppedHandle = await open(path, new OpenOptions("r+"));
        abandonClose(droppedHandle);
        if (!droppedHandle.isClosed()) throw new Error("dropped close state");
        try { await droppedHandle.read(0, 1); throw new Error("read accepted after close"); }
        catch (error) { if (!error.message.startsWith("EBADF:")) throw move(error); }
        await droppedHandle.close();
        if (!droppedHandle.isClosed()) throw new Error("dropped close finish");
        stdout().write("dropped close\n");
    } finally {
        unlinkSync(path);
    }
}
