import { setTimeout } from "node:timers/promises";
import { stdout } from "node:process";

function cancel(): void {
    const wait = setTimeout(100000);
}

export function main(): void {
    cancel();
    stdout().write("released\n");
}
