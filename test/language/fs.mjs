import * as fs from "node:fs";

// The forms that tsonic-js gives bytes: a list is `{ data, count }`, a slice `{ data, start, count }`.
const view = slice => slice.data.subarray(slice.start, slice.start + slice.count);
const list = data => ({ data, count: data.length });

export function statNumbers(path, follow) {
    const found = (follow ? fs.statSync : fs.lstatSync)(path, { bigint: true });
    return [found.mode, found.size, found.mtimeNs / 1000000000n, found.mtimeNs % 1000000000n];
}
export function pathExists(path) { return fs.existsSync(path); }
export function readBytes(path) { return list(fs.readFileSync(path)); }
export function readText(path) { return fs.readFileSync(path, "utf8"); }
export function writeBytes(path, data, append) { (append ? fs.appendFileSync : fs.writeFileSync)(path, view(data)); }
export function writeText(path, data, append) { (append ? fs.appendFileSync : fs.writeFileSync)(path, data); }
export function copyContents(source, target) { fs.copyFileSync(source, target); }
export function makeFolder(path, parents) { fs.mkdirSync(path, { recursive: parents }); }
export function makeTemporary(prefix) { return fs.mkdtempSync(prefix); }
export function listFolder(path) { return fs.readdirSync(path); }
export function fullPath(path) { return fs.realpathSync(path); }
export function renameEntry(source, target) { fs.renameSync(source, target); }
export function makeLink(target, path) { fs.symlinkSync(target, path); }
export function removeFile(path) { fs.unlinkSync(path); }
export function removeEntry(path, force, recursive) { fs.rmSync(path, { force, recursive }); }
