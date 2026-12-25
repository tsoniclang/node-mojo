import { toStats } from "./fs/from-native";
import {
    CopyOptions, GlobOptions, MakeDirectoryOptions, OpenOptions, ReadDirectoryEntriesOptions, ReadDirectoryOptions,
    RmOptions, StatOptions, validateLength, validatePosition, validateTime
} from "./fs/options";
import { join } from "./path";
import { Dirent, StatFs, Stats } from "./fs/stats";

export { Dirent, StatFs, Stats, WatchEvent } from "./fs/stats";
export {
    CopyOptions, GlobOptions, MakeDirectoryOptions, OpenOptions, ReadDirectoryEntriesOptions,
    ReadDirectoryOptions, RmOptions, StatOptions, StreamOptions, WatchOptions, WriteStreamOptions
} from "./fs/options";

declare function statNumbers(path: string, follow: boolean): int64[4];
declare function statOptional(path: string, follow: boolean, required: boolean): int64[4] | null;
declare function pathExists(path: string): boolean;
declare function readBytes(path: string): uint8[];
declare function readText(path: string): string;
declare function writeBytes(path: string, data: Slice<uint8>, append: boolean): void;
declare function writeText(path: string, data: string, append: boolean): void;
declare function copyContents(source: string, target: string): void;
declare function makeFolder(path: string, parents: boolean): string | null;
declare function makeTemporary(prefix: string): string;
declare function listFolder(path: string): string[];
declare function fullPath(path: string): string;
declare function renameEntry(source: string, target: string): void;
declare function makeLink(target: string, path: string): void;
declare function removeFile(path: string): void;
declare function removeEntry(path: string, force: boolean, recursive: boolean): void;

declare function accessPath(path: string, mode: uint32): void;
declare function changeMode(path: string, mode: uint32): void;
declare function changeOwner(path: string, uid: int32, gid: int32, follow: boolean): void;
declare function changeTimes(path: string, atime: float64, mtime: float64, follow: boolean): void;
declare function makeHardLink(path: string, destination: string): void;
declare function readLink(path: string): string;
declare function removeFolder(path: string): void;
declare function truncateFile(path: string, length: int64): void;
declare function fileSystemNumbers(path: string): int64[7];
declare function directoryKinds(path: string, kinds: mut<uint8[]>): string[];

export class constants {
    private constructor() {}
    static readonly F_OK: uint32 = 0;
    static readonly R_OK: uint32 = 4;
    static readonly W_OK: uint32 = 2;
    static readonly X_OK: uint32 = 1;
}

export function accessSync(path: string): void { accessPath(path, 0); }

export function accessSync(path: string, mode: uint32): void { accessPath(path, mode); }

export function chmodSync(path: string, mode: uint32): void {
    if (mode > 4095) throw new Error("ERR_OUT_OF_RANGE: The mode must be between 0 and 4095");
    changeMode(path, mode);
}

export function chownSync(path: string, uid: int32, gid: int32): void { changeOwner(path, uid, gid, true); }

export function lchownSync(path: string, uid: int32, gid: int32): void { changeOwner(path, uid, gid, false); }

export function linkSync(existing: string, path: string): void { makeHardLink(existing, path); }

export function readlinkSync(path: string): string { return readLink(path); }

export function truncateSync(path: string, length: int64): void {
    validateLength(length);
    truncateFile(path, length);
}

export function rmdirSync(path: string): void { removeFolder(path); }

export function utimesSync(path: string, atimeSeconds: float64, mtimeSeconds: float64): void {
    validateTime(atimeSeconds);
    validateTime(mtimeSeconds);
    changeTimes(path, atimeSeconds, mtimeSeconds, true);
}

export function lutimesSync(path: string, atimeSeconds: float64, mtimeSeconds: float64): void {
    validateTime(atimeSeconds);
    validateTime(mtimeSeconds);
    changeTimes(path, atimeSeconds, mtimeSeconds, false);
}

export function statfsSync(path: string): StatFs {
    const found = fileSystemNumbers(path);
    return new StatFs(found[0], found[1], found[2], found[3], found[4], found[5], found[6]);
}

export function appendFileSync(path: string, data: string): void { writeText(path, data, true); }

export function appendFileSync(path: string, data: Slice<uint8>): void { writeBytes(path, data, true); }

export function copyFileSync(from: string, to: string): void { copyContents(from, to); }

export function existsSync(path: string): boolean { return pathExists(path); }

export function lstatSync(path: string): Stats { return toStats(statNumbers(path, false)); }

export function mkdirSync(path: string): void { makeFolder(path, false); }

export function mkdirSync(path: string, options: MakeDirectoryOptions): string | null {
    return makeFolder(path, options.recursive ?? false);
}

export function mkdtempSync(prefix: string): string { return makeTemporary(prefix); }

export function readFileSync(path: string): uint8[] { return readBytes(path); }

export function readFileSync(path: string, encoding: string): string {
    if (encoding !== "utf8") {
        throw new Error("ERR_INVALID_ARG_VALUE: The encoding must be utf8");
    }
    return readText(path);
}

export function readdirSync(path: string): string[] { return listFolder(path); }

export function realpathSync(path: string): string { return fullPath(path); }

export function renameSync(from: string, to: string): void { renameEntry(from, to); }

export function rmSync(path: string): void { removeEntry(path, false, false); }

export function rmSync(path: string, options: RmOptions): void {
    removeEntry(path, options.force ?? false, options.recursive ?? false);
}

export function statSync(path: string): Stats { return toStats(statNumbers(path, true)); }

export function symlinkSync(target: string, path: string): void { makeLink(target, path); }

export function unlinkSync(path: string): void { removeFile(path); }

export function writeFileSync(path: string, data: string): void { writeText(path, data, false); }

export function writeFileSync(path: string, data: Slice<uint8>): void { writeBytes(path, data, false); }

function statWithOptions(path: string, follow: boolean, options: StatOptions): Stats | null {
    const values = statOptional(path, follow, options.throwIfNoEntry ?? true);
    return values === null ? null : toStats(values);
}

export function statSync(path: string, options: StatOptions): Stats | null {
    return statWithOptions(path, true, options);
}

export function lstatSync(path: string, options: StatOptions): Stats | null {
    return statWithOptions(path, false, options);
}

export function symlinkSync(target: string, path: string, type: string): void {
    if (type !== "file" && type !== "dir" && type !== "junction") {
        throw new Error("ERR_INVALID_ARG_VALUE: The symlink type must be file, dir or junction");
    }
    makeLink(target, path);
}

function dirent(name: string, parent: string, kind: uint8): Dirent {
    return new Dirent(name, parent, kind === 8, kind === 4, kind === 10, kind === 1, kind === 12, kind === 6, kind === 2);
}

function* directory(path: owned<string>, recursive: owned<boolean>): Sequence<Dirent> {
    let pending: string[] = [path];
    for (let i: uint32 = 0; i < pending.count; i += 1) {
        const parent = pending[i];
        let kinds: uint8[] = [];
        const names = directoryKinds(parent, kinds);
        for (let j: uint32 = 0; j < names.count; j += 1) {
            if (recursive && kinds[j] === 4) pending.add(join(parent, names[j]));
            yield dirent(names[j], parent, kinds[j]);
        }
    }
}

export function opendirSync(path: string): Sequence<Dirent> { return directory(path, false); }

export function readdirEntriesSync(path: string): Dirent[] {
    return readdirEntriesSync(path, new ReadDirectoryEntriesOptions());
}

export function readdirEntriesSync(path: string, options: ReadDirectoryEntriesOptions): Dirent[] {
    let result: Dirent[] = [];
    for (const entry of directory(path, options.recursive ?? false)) result.add(move(entry));
    return move(result);
}

export function readdirSync(path: string, options: ReadDirectoryOptions): string[] {
    if (!(options.recursive ?? false)) return listFolder(path);
    let result: string[] = [];
    let pending: string[] = [""];
    for (let i: uint32 = 0; i < pending.count; i += 1) {
        const parent = pending[i];
        let kinds: uint8[] = [];
        const names = directoryKinds(join(path, parent), kinds);
        for (let j: uint32 = 0; j < names.count; j += 1) {
            const relative = join(parent, names[j]);
            result.add(relative);
            if (kinds[j] === 4) pending.add(relative);
        }
    }
    return move(result);
}
