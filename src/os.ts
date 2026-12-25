import { variable as env } from "./system/context";
import { errors, priorities, signals } from "./os/constants";
import {
    CpuInfo,
    NetworkAddress,
    NetworkInterface,
    OsConstants,
    UserInfo
} from "./os/values";

export {
    CpuInfo,
    NetworkAddress,
    NetworkInterface,
    OsConstants,
    UserInfo
} from "./os/values";

declare function targetArchitecture(): string;
declare function processors(): uint32;
declare function accountFolder(): string;
declare function machineName(): string;
declare function kernelMachine(): string;
declare function releaseName(): string;
declare function versionName(): string;
declare function systemName(): string;
declare function freeMemory(): int64;
declare function totalMemory(): int64;
declare function systemUptime(): float64;
declare function loadAverages(): float64[];
declare function cpuSnapshot(
    models: mut<string[]>,
    speeds: mut<uint32[]>,
    times: mut<float64[]>
): void;
declare function networkSnapshot(
    interfaceNames: mut<string[]>,
    owners: mut<uint32[]>,
    addresses: mut<string[]>,
    netmasks: mut<string[]>,
    families: mut<int32[]>,
    macs: mut<string[]>,
    internals: mut<boolean[]>,
    scopeIds: mut<int64[]>
): void;
declare function accountDetails(
    username: mut<string>,
    uid: mut<int64>,
    gid: mut<int64>,
    shell: mut<string>,
    homedir: mut<string>
): void;
declare function processPriority(pid: int32): int32;
declare function setProcessPriority(pid: int32, priority: int32): void;

export function EOL(): string { return "\n"; }

export function arch(): string { return targetArchitecture(); }

export function availableParallelism(): uint32 { return processors(); }

export function constants(): OsConstants {
    return new OsConstants(signals(), errors(), priorities());
}

export function cpus(): CpuInfo[] {
    let models: string[] = [];
    let speeds: uint32[] = [];
    let times: float64[] = [];
    cpuSnapshot(models, speeds, times);
    let result: CpuInfo[] = [];
    for (let i: uint32 = 0; i < models.count; i += 1) {
        const at = i * 5;
        result.add(new CpuInfo(
            models[i],
            speeds[i],
            times[at],
            times[at + 1],
            times[at + 2],
            times[at + 3],
            times[at + 4]
        ));
    }
    return move(result);
}

export function devNull(): string { return "/dev/null"; }

export function endianness(): string { return "LE"; }

export function freemem(): int64 {
    return toBytes(
        freeMemory(),
        "ERR_OUT_OF_RANGE: The free memory cannot be negative"
    );
}

export function getPriority(): int32 { return processPriority(0); }

export function getPriority(pid: int32): int32 { return processPriority(pid); }

export function homedir(): string { return env("HOME") ?? accountFolder(); }

export function hostname(): string { return machineName(); }

export function loadavg(): float64[] { return loadAverages(); }

export function machine(): string { return kernelMachine(); }

export function networkInterfaces(): NetworkInterface[] {
    let names: string[] = [];
    let owners: uint32[] = [];
    let addresses: string[] = [];
    let netmasks: string[] = [];
    let families: int32[] = [];
    let macs: string[] = [];
    let internals: boolean[] = [];
    let scopeIds: int64[] = [];
    networkSnapshot(names, owners, addresses, netmasks, families, macs, internals, scopeIds);
    const order = sortedOrder(names);
    let result: NetworkInterface[] = [];
    for (const owner of order) {
        let found: NetworkAddress[] = [];
        for (let i: uint32 = 0; i < owners.count; i += 1) {
            if (owners[i] !== owner) continue;
            let scopeId: uint32 | null = null;
            if (scopeIds[i] >= 0) {
                scopeId = toUint32Exact(
                    scopeIds[i],
                    "ERR_OUT_OF_RANGE: The network scope ID must be between 0 and 4294967295"
                );
            }
            found.add(new NetworkAddress(
                addresses[i],
                netmasks[i],
                familyText(families[i]),
                macs[i],
                internals[i],
                scopeId
            ));
        }
        result.add(new NetworkInterface(names[owner], move(found)));
    }
    return move(result);
}

export function platform(): string { return "linux"; }

export function release(): string { return releaseName(); }

export function setPriority(priority: int32): void {
    validatePriority(priority);
    setProcessPriority(0, priority);
}

export function setPriority(pid: int32, priority: int32): void {
    validatePriority(priority);
    setProcessPriority(pid, priority);
}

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

export function totalmem(): int64 {
    return toBytes(
        totalMemory(),
        "ERR_OUT_OF_RANGE: The total memory cannot be negative"
    );
}

export function type(): string { return systemName(); }

export function uptime(): float64 { return systemUptime(); }

export function userInfo(): UserInfo {
    let username = "";
    let uid: int64 = 0;
    let gid: int64 = 0;
    let shell = "";
    let home = "";
    accountDetails(username, uid, gid, shell, home);
    return new UserInfo(
        username,
        toInt32Exact(
            uid,
            "ERR_OUT_OF_RANGE: The user ID must be between -2147483648 and 2147483647"
        ),
        toInt32Exact(
            gid,
            "ERR_OUT_OF_RANGE: The group ID must be between -2147483648 and 2147483647"
        ),
        shell,
        home
    );
}

export function version(): string { return versionName(); }

function familyText(family: int32): string {
    return family === 4 ? "IPv4" : "IPv6";
}

function sortedOrder(names: string[]): uint32[] {
    let order: uint32[] = [];
    for (let i: uint32 = 0; i < names.count; i += 1) order.add(i);
    for (let i: uint32 = 1; i < order.count; i += 1) {
        const current = order[i];
        let at = i;
        while (at > 0 && names[order[at - 1]].compare(names[current]) > 0) {
            order[at] = order[at - 1];
            at -= 1;
        }
        order[at] = current;
    }
    return move(order);
}

function toBytes(value: int64, message: string): int64 {
    if (value < 0) {
        throw new Error(message);
    }
    return value;
}

function toInt32Exact(value: int64, message: string): int32 {
    if (value < -2147483648 || value > 2147483647) {
        throw new Error(message);
    }
    return int32(value);
}

function toUint32Exact(value: int64, message: string): uint32 {
    if (value < 0 || value > 4294967295) {
        throw new Error(message);
    }
    return uint32(value);
}

function validatePriority(priority: int32): void {
    if (priority < -20 || priority > 19) {
        throw new Error("ERR_OUT_OF_RANGE: The priority must be between -20 and 19");
    }
}
