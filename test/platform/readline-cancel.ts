import { createInterface, Interface } from "node:readline/promises";
import { ReadLineOptions } from "node:readline";
import { PassThrough } from "node:stream";
import { stdout } from "node:process";

function abandon(reader: Interface): void {
    const ignored = reader.question("unused");
}

export async function main(): Task<void> {
    const input = new PassThrough();
    const feed = copy(input);
    const reader = createInterface(new ReadLineOptions(move(input)));
    abandon(reader);
    const answer = reader.question("next");
    await feed.write("line\n");
    stdout().write(await move(answer));
    reader.close();
    await feed.write("tail");
    const tail = await feed.read();
    if (tail === null || tail.count !== 4) throw new Error("input lost");
    feed.close();
}
