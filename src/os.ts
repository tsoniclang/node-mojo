import { env } from "./process";

declare function machine(): string;
declare function processors(): uint32;
declare function accountFolder(): string;
declare function machineName(): string;

export function EOL(): string { return "\n"; }

export function arch(): string { return machine(); }

export function availableParallelism(): uint32 { return processors(); }

export function homedir(): string { return env("HOME") ?? accountFolder(); }

export function hostname(): string { return machineName(); }

export function platform(): string { return "linux"; }

export function tmpdir(): string {
    let folder = env("TMPDIR") ?? "";
    if (folder.isEmpty) folder = env("TMP") ?? "";
    if (folder.isEmpty) folder = env("TEMP") ?? "";
    if (folder.isEmpty) return "/tmp";
    if (folder !== "/" && folder.endsWith("/")) {
        return folder.slice(folder.start, folder.findLast("/") ?? folder.end);
    }
    return folder;
}
