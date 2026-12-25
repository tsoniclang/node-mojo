declare function digestText(algorithm: string, data: string): string;
declare function digestBytes(algorithm: string, data: Slice<uint8>): string;
declare function randomList(count: uint32): uint8[];
declare function uuidText(): string;

export function hash(algorithm: string, data: string): string {
    return digestText(algorithm, data);
}

export function hash(algorithm: string, data: Slice<uint8>): string {
    return digestBytes(algorithm, data);
}

export function randomBytes(count: uint32): uint8[] {
    return randomList(count);
}

export function randomUUID(): string { return uuidText(); }
