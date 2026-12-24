import { hash, randomBytes, randomUUID } from "node:crypto";

export function digestText(algorithm, data) { return hash(algorithm, data); }
export function digestBytes(algorithm, data) { return hash(algorithm, data.data.subarray(data.start, data.start + data.count)); }
export function randomList(count) { return { data: randomBytes(count), count }; }
export function uuidText() { return randomUUID(); }
