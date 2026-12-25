import { env } from "./process";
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
    speeds: mut<float64[]>,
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
    let signals = new Map<string, int32>();
    signals.reserve(33);
    signals.set("SIGHUP", 1);
    signals.set("SIGINT", 2);
    signals.set("SIGQUIT", 3);
    signals.set("SIGILL", 4);
    signals.set("SIGTRAP", 5);
    signals.set("SIGABRT", 6);
    signals.set("SIGIOT", 6);
    signals.set("SIGBUS", 7);
    signals.set("SIGFPE", 8);
    signals.set("SIGKILL", 9);
    signals.set("SIGUSR1", 10);
    signals.set("SIGSEGV", 11);
    signals.set("SIGUSR2", 12);
    signals.set("SIGPIPE", 13);
    signals.set("SIGALRM", 14);
    signals.set("SIGTERM", 15);
    signals.set("SIGCHLD", 17);
    signals.set("SIGSTKFLT", 16);
    signals.set("SIGCONT", 18);
    signals.set("SIGSTOP", 19);
    signals.set("SIGTSTP", 20);
    signals.set("SIGTTIN", 21);
    signals.set("SIGTTOU", 22);
    signals.set("SIGURG", 23);
    signals.set("SIGXCPU", 24);
    signals.set("SIGXFSZ", 25);
    signals.set("SIGVTALRM", 26);
    signals.set("SIGPROF", 27);
    signals.set("SIGWINCH", 28);
    signals.set("SIGIO", 29);
    signals.set("SIGPOLL", 29);
    signals.set("SIGPWR", 30);
    signals.set("SIGSYS", 31);
    let errno = new Map<string, int32>();
    errno.reserve(79);
    errno.set("E2BIG", 7);
    errno.set("EACCES", 13);
    errno.set("EADDRINUSE", 98);
    errno.set("EADDRNOTAVAIL", 99);
    errno.set("EAFNOSUPPORT", 97);
    errno.set("EAGAIN", 11);
    errno.set("EALREADY", 114);
    errno.set("EBADF", 9);
    errno.set("EBADMSG", 74);
    errno.set("EBUSY", 16);
    errno.set("ECANCELED", 125);
    errno.set("ECHILD", 10);
    errno.set("ECONNABORTED", 103);
    errno.set("ECONNREFUSED", 111);
    errno.set("ECONNRESET", 104);
    errno.set("EDEADLK", 35);
    errno.set("EDESTADDRREQ", 89);
    errno.set("EDOM", 33);
    errno.set("EDQUOT", 122);
    errno.set("EEXIST", 17);
    errno.set("EFAULT", 14);
    errno.set("EFBIG", 27);
    errno.set("EHOSTUNREACH", 113);
    errno.set("EIDRM", 43);
    errno.set("EILSEQ", 84);
    errno.set("EINPROGRESS", 115);
    errno.set("EINTR", 4);
    errno.set("EINVAL", 22);
    errno.set("EIO", 5);
    errno.set("EISCONN", 106);
    errno.set("EISDIR", 21);
    errno.set("ELOOP", 40);
    errno.set("EMFILE", 24);
    errno.set("EMLINK", 31);
    errno.set("EMSGSIZE", 90);
    errno.set("EMULTIHOP", 72);
    errno.set("ENAMETOOLONG", 36);
    errno.set("ENETDOWN", 100);
    errno.set("ENETRESET", 102);
    errno.set("ENETUNREACH", 101);
    errno.set("ENFILE", 23);
    errno.set("ENOBUFS", 105);
    errno.set("ENODATA", 61);
    errno.set("ENODEV", 19);
    errno.set("ENOENT", 2);
    errno.set("ENOEXEC", 8);
    errno.set("ENOLCK", 37);
    errno.set("ENOLINK", 67);
    errno.set("ENOMEM", 12);
    errno.set("ENOMSG", 42);
    errno.set("ENOPROTOOPT", 92);
    errno.set("ENOSPC", 28);
    errno.set("ENOSR", 63);
    errno.set("ENOSTR", 60);
    errno.set("ENOSYS", 38);
    errno.set("ENOTCONN", 107);
    errno.set("ENOTDIR", 20);
    errno.set("ENOTEMPTY", 39);
    errno.set("ENOTSOCK", 88);
    errno.set("ENOTSUP", 95);
    errno.set("ENOTTY", 25);
    errno.set("ENXIO", 6);
    errno.set("EOPNOTSUPP", 95);
    errno.set("EOVERFLOW", 75);
    errno.set("EPERM", 1);
    errno.set("EPIPE", 32);
    errno.set("EPROTO", 71);
    errno.set("EPROTONOSUPPORT", 93);
    errno.set("EPROTOTYPE", 91);
    errno.set("ERANGE", 34);
    errno.set("EROFS", 30);
    errno.set("ESPIPE", 29);
    errno.set("ESRCH", 3);
    errno.set("ESTALE", 116);
    errno.set("ETIME", 62);
    errno.set("ETIMEDOUT", 110);
    errno.set("ETXTBSY", 26);
    errno.set("EWOULDBLOCK", 11);
    errno.set("EXDEV", 18);
    let priority = new Map<string, int32>();
    priority.reserve(6);
    priority.set("PRIORITY_LOW", 19);
    priority.set("PRIORITY_BELOW_NORMAL", 10);
    priority.set("PRIORITY_NORMAL", 0);
    priority.set("PRIORITY_ABOVE_NORMAL", -7);
    priority.set("PRIORITY_HIGH", -14);
    priority.set("PRIORITY_HIGHEST", -20);
    return new OsConstants(move(signals), move(errno), move(priority));
}

export function cpus(): CpuInfo[] {
    let models: string[] = [];
    let speeds: float64[] = [];
    let times: float64[] = [];
    cpuSnapshot(models, speeds, times);
    let result: CpuInfo[] = [];
    for (let i: uint32 = 0; i < models.count; i += 1) {
        const at = i * 5;
        result.add(new CpuInfo(
            models[i],
            toUint32(speeds[i], "ERR_OUT_OF_RANGE: The CPU speed in MHz must be between 0 and 4294967295"),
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
        "ERR_OUT_OF_RANGE: The free memory must be between 0 and 9007199254740991 bytes"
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
        "ERR_OUT_OF_RANGE: The total memory must be between 0 and 9007199254740991 bytes"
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
    if (value < 0 || value > 9007199254740991) {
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

function toUint32(value: float64, message: string): uint32 {
    if (!(value >= 0.0 && value <= 4294967295.0)) {
        throw new Error(message);
    }
    return uint32(value);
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
