import { monitorEventLoopDelay } from "node:perf_hooks";
import { stdout } from "node:process";

export function main(): void {
    const monitor = monitorEventLoopDelay(1);
    if (!monitor.enable()) throw new Error("enable");
    stdout().write("enabled\n");
}
