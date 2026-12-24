declare function digestText(algorithm: string, data: string): string;
declare function digestBytes(algorithm: string, data: Slice<uint8>): string;
declare function randomList(count: uint32): uint8[];
declare function uuidText(): string;

export function hash(algorithm: string, data: string): string {
    checkAlgorithm(algorithm);
    return digestText(algorithm, data);
}

export function hash(algorithm: string, data: Slice<uint8>): string {
    checkAlgorithm(algorithm);
    return digestBytes(algorithm, data);
}

export function randomBytes(count: uint32): uint8[] {
    if (count > 2147483647) {
        throw new Error("ERR_OUT_OF_RANGE: The count must be at most 2147483647");
    }
    return randomList(count);
}

export function randomUUID(): string { return uuidText(); }

function checkAlgorithm(algorithm: string): void {
    if (algorithm !== "md5" && algorithm !== "sha1" && algorithm !== "sha256" && algorithm !== "sha384"
        && algorithm !== "sha512") {
        throw new Error("ERR_INVALID_ARG_VALUE: The algorithm must be md5, sha1, sha256, sha384 or sha512");
    }
}
