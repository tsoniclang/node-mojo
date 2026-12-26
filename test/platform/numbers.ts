import { ZlibOptions, gzipSync, gunzipSync } from "node:zlib";
import { format } from "node:util";
import { Buffer } from "node:buffer";
import { matchesGlob } from "node:path";
import { URLSearchParams } from "node:url";
import { setTimeout } from "node:timers";
import { setTimeout as delay } from "node:timers/promises";
import { stdout } from "node:process";

function boundaries(): void {
    const pattern = "{-9223372036854775808..9223372036854775807..3}";
    if (!matchesGlob("-9223372036854775808", pattern)) throw new Error("first");
    if (!matchesGlob("9223372036854775807", pattern)) throw new Error("last");
    if (matchesGlob("9223372036854775806", pattern)) throw new Error("middle");
    const params = new URLSearchParams();
    params.append("😀", "a");
    params.append("\uE000", "b");
    params.sort();
    if (params.keys()[0] !== "\uE000") throw new Error("UTF-8 order");
}

function encodings(): void {
    const expected: uint8[] = [0];
    const pair: uint8[] = [61, 216, 0, 222];
    if (!Buffer.equals(Buffer.from("😀", "ascii"), expected)) throw new Error("ascii bytes");
    if (!Buffer.equals(Buffer.from("😀", "latin1"), expected)) throw new Error("latin1 bytes");
    if (!Buffer.equals(Buffer.from("😀", "utf16le"), pair)) throw new Error("utf16le bytes");
    if (Buffer.byteLength("😀", "ascii") !== 1) throw new Error("ascii length");
    if (Buffer.byteLength("😀", "latin1") !== 1) throw new Error("latin1 length");
    if (Buffer.byteLength("😀", "utf16le") !== 4) throw new Error("utf16le length");
}

export async function main(): Task<void> {
    if (format("%d/%i/%f", "", "12px", "0x10") !== "NaN/NaN/NaN") throw new Error("whole numeric fields");
    if (format("%i/%i/%d", "1e2", "-2.4", " 1.5 ") !== "100/-2/1.5") throw new Error("numeric fields");
    let bound = new ZlibOptions();
    bound.maxOutputLength = 9223372036854775807;
    const sample: uint8[] = [65, 66];
    const compressed = gzipSync(sample, bound);
    const decoded = gunzipSync(compressed, bound);
    if (decoded.count !== 2 || decoded[1] !== 66) throw new Error("int64 output bound");
    encodings();
    boundaries();
    const fired = new Shared<Atomic<boolean>>(new Atomic<boolean>(false));
    const target = copy(fired);
    const timer = setTimeout(move((): void => { target.value.store(true); }), 4294967295);
    timer.refresh();
    await delay(0);
    await delay(4);
    if (timer.isClosed() || fired.value.load()) throw new Error("shortened delay");
    timer.close();
    stdout().write("native limits\n");
}
