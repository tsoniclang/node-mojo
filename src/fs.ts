import { toStats } from "./fs/stats";

declare function statNumbers(path: string, follow: boolean): int64[4];
declare function pathExists(path: string): boolean;
declare function readBytes(path: string): uint8[];
declare function readText(path: string): string;
declare function writeBytes(path: string, data: Slice<uint8>, append: boolean): void;
declare function writeText(path: string, data: string, append: boolean): void;
declare function copyContents(source: string, target: string): void;
declare function makeFolder(path: string, parents: boolean): void;
declare function makeTemporary(prefix: string): string;
declare function listFolder(path: string): string[];
declare function fullPath(path: string): string;
declare function renameEntry(source: string, target: string): void;
declare function makeLink(target: string, path: string): void;
declare function removeFile(path: string): void;
declare function removeEntry(path: string, force: boolean, recursive: boolean): void;

export class MakeDirectoryOptions {
    recursive: boolean | null;

    constructor() { this.recursive = null; }
}

export class RmOptions {
    force: boolean | null;
    recursive: boolean | null;

    constructor() {
        this.force = null;
        this.recursive = null;
    }
}

export class Stats {
    readonly size: int64;
    readonly mtimeMs: float64;
    private readonly file: boolean;
    private readonly folder: boolean;
    private readonly link: boolean;

    constructor(size: int64, mtimeMs: float64, file: boolean, folder: boolean, link: boolean) {
        this.size = size;
        this.mtimeMs = mtimeMs;
        this.file = file;
        this.folder = folder;
        this.link = link;
    }

    isFile(): boolean { return this.file; }
    isDirectory(): boolean { return this.folder; }
    isSymbolicLink(): boolean { return this.link; }
}

export function appendFileSync(path: string, data: string): void { writeText(path, data, true); }

export function copyFileSync(from: string, to: string): void { copyContents(from, to); }

export function existsSync(path: string): boolean { return pathExists(path); }

export function lstatSync(path: string): Stats { return toStats(statNumbers(path, false)); }

export function mkdirSync(path: string): void { makeFolder(path, false); }

export function mkdirSync(path: string, options: MakeDirectoryOptions): void {
    makeFolder(path, options.recursive ?? false);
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
