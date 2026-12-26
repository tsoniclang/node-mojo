import { StatOptions, cpSync, readlinkSync, statSync, symlinkSync, writeFileSync } from "node:fs";
import { stdout } from "node:process";

export function main(): void {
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
    stdout().write("native file rules\n");
}
