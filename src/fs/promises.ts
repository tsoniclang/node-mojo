import { toStats } from "./from-native";
import { validateLength, validateTime } from "./options";
import { MakeDirectoryOptions, RmOptions, StatFs, StatOptions, Stats } from "../fs";

declare function statNumbersTask(path: string, follow: boolean): Task<int64[4]>;
declare function statOptionalTask(path: string, follow: boolean, required: boolean): Task<int64[4] | null>;
declare function readBytesTask(path: string): Task<uint8[]>;
declare function readTextTask(path: string): Task<string>;
declare function writeBytesTask(path: string, data: owned<uint8[]>, append: boolean): Task<void>;
declare function writeTextTask(path: string, data: string, append: boolean): Task<void>;
declare function copyContentsTask(source: string, target: string): Task<void>;
declare function makeFolderTask(path: string, parents: boolean): Task<string | null>;
declare function makeTemporaryTask(prefix: string): Task<string>;
declare function listFolderTask(path: string): Task<string[]>;
declare function renameEntryTask(source: string, target: string): Task<void>;
declare function makeLinkTask(target: string, path: string): Task<void>;
declare function removeFileTask(path: string): Task<void>;
declare function removeEntryTask(path: string, force: boolean, recursive: boolean): Task<void>;
declare function accessPathTask(path: string, mode: uint32): Task<void>;
declare function changeModeTask(path: string, mode: uint32): Task<void>;
declare function changeOwnerTask(path: string, uid: int32, gid: int32, follow: boolean): Task<void>;
declare function changeTimesTask(path: string, atime: float64, mtime: float64, follow: boolean): Task<void>;
declare function makeHardLinkTask(path: string, destination: string): Task<void>;
declare function readLinkTask(path: string): Task<string>;
declare function removeFolderTask(path: string): Task<void>;
declare function truncateFileTask(path: string, length: int64): Task<void>;
declare function fileSystemNumbersTask(path: string): Task<int64[7]>;

export function access(path: string): Task<void> { return accessPathTask(path, 0); }
export function access(path: string, mode: uint32): Task<void> { return accessPathTask(path, mode); }
export function appendFile(path: string, data: string): Task<void> { return writeTextTask(path, data, true); }
export function appendFile(path: string, data: owned<uint8[]>): Task<void> { return writeBytesTask(path, move(data), true); }

export async function chmod(path: string, mode: uint32): Task<void> {
    if (mode > 4095) throw new Error("ERR_OUT_OF_RANGE: The mode must be between 0 and 4095");
    await changeModeTask(path, mode);
}

export function chown(path: string, uid: int32, gid: int32): Task<void> { return changeOwnerTask(path, uid, gid, true); }
export function copyFile(from: string, to: string): Task<void> { return copyContentsTask(from, to); }
export function lchown(path: string, uid: int32, gid: int32): Task<void> { return changeOwnerTask(path, uid, gid, false); }
export function link(existing: string, path: string): Task<void> { return makeHardLinkTask(existing, path); }

export async function lstat(path: string): Task<Stats> { return toStats(await statNumbersTask(path, false)); }

export async function lstat(path: string, options: StatOptions): Task<Stats | null> {
    const found = await statOptionalTask(path, false, options.throwIfNoEntry ?? true);
    return found === null ? null : toStats(found);
}

export async function lutimes(path: string, atimeSeconds: float64, mtimeSeconds: float64): Task<void> {
    validateTime(atimeSeconds);
    validateTime(mtimeSeconds);
    await changeTimesTask(path, atimeSeconds, mtimeSeconds, false);
}

export async function mkdir(path: string): Task<void> { await makeFolderTask(path, false); }
export function mkdir(path: string, options: MakeDirectoryOptions): Task<string | null> {
    return makeFolderTask(path, options.recursive ?? false);
}

export function mkdtemp(prefix: string): Task<string> { return makeTemporaryTask(prefix); }
export function readFile(path: string): Task<uint8[]> { return readBytesTask(path); }

export async function readFile(path: string, encoding: string): Task<string> {
    if (encoding !== "utf8") throw new Error("ERR_INVALID_ARG_VALUE: The encoding must be utf8");
    return await readTextTask(path);
}

export function readdir(path: string): Task<string[]> { return listFolderTask(path); }
export function readlink(path: string): Task<string> { return readLinkTask(path); }
export function rename(from: string, to: string): Task<void> { return renameEntryTask(from, to); }
export function rm(path: string): Task<void> { return removeEntryTask(path, false, false); }
export function rm(path: string, options: RmOptions): Task<void> {
    return removeEntryTask(path, options.force ?? false, options.recursive ?? false);
}
export function rmdir(path: string): Task<void> { return removeFolderTask(path); }
export async function stat(path: string): Task<Stats> { return toStats(await statNumbersTask(path, true)); }

export async function statfs(path: string): Task<StatFs> {
    const found = await fileSystemNumbersTask(path);
    return new StatFs(found[0], found[1], found[2], found[3], found[4], found[5], found[6]);
}

export function symlink(target: string, path: string): Task<void> { return makeLinkTask(target, path); }

export async function symlink(target: string, path: string, type: string): Task<void> {
    if (type !== "file" && type !== "dir" && type !== "junction") {
        throw new Error("ERR_INVALID_ARG_VALUE: The symlink type must be file, dir or junction");
    }
    await makeLinkTask(target, path);
}

export async function truncate(path: string, length: int64): Task<void> {
    validateLength(length);
    await truncateFileTask(path, length);
}

export function unlink(path: string): Task<void> { return removeFileTask(path); }

export async function utimes(path: string, atimeSeconds: float64, mtimeSeconds: float64): Task<void> {
    validateTime(atimeSeconds);
    validateTime(mtimeSeconds);
    await changeTimesTask(path, atimeSeconds, mtimeSeconds, true);
}

export function writeFile(path: string, data: string): Task<void> { return writeTextTask(path, data, false); }
export function writeFile(path: string, data: owned<uint8[]>): Task<void> { return writeBytesTask(path, move(data), false); }
