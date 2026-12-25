import { Header, Format, requestLine, statusLine, checkTrailer } from "./headers";
import { headLimit, fieldLimit, checkSize } from "./framing";
import { Connection } from "./connection";
import { hexDigit } from "../text/hex";

function append(bytes: mut<uint8[]>, value: string): void {
    for (const code of value) {
        checkSize(bytes.count + 1, headLimit);
        bytes.add(uint8(code));
    }
}

function crlf(bytes: mut<uint8[]>): void {
    checkSize(bytes.count + 2, headLimit);
    bytes.add(13);
    bytes.add(10);
}

function headBytes(line: string, fields: Header[]): uint8[] {
    checkSize(fields.count, fieldLimit);
    let bytes: uint8[] = [];
    append(bytes, line);
    crlf(bytes);
    for (const entry of fields) {
        append(bytes, entry.name);
        append(bytes, ": ");
        append(bytes, entry.value);
        crlf(bytes);
    }
    crlf(bytes);
    return move(bytes);
}

export class Output {
    readonly head: uint8[];
    readonly chunked: boolean;
    readonly length: uint64 | null;
    readonly persistent: boolean;

    constructor(line: string, headers: owned<Header[]>, stream: boolean, request: boolean, legacy: boolean) {
        const format = new Format(headers);
        if (format.transfer && !format.chunked) {
            throw new Error("HPE_INVALID_TRANSFER_ENCODING: Expected final chunked coding");
        }
        const length = format.length;
        if (request && !stream && length !== null && length !== 0) {
            throw new Error("ERR_HTTP_CONTENT_LENGTH_MISMATCH: Missing body");
        }
        this.chunked = !legacy && (format.chunked || (stream && length === null));
        if (this.chunked && !format.chunked) headers.add(new Header("Transfer-Encoding", "chunked"));
        this.length = request || stream ? length : null;
        this.persistent = !format.close && !(legacy && stream && length === null);
        this.head = headBytes(line, headers);
    }
}

export function outgoing(method: string, target: string, headers: owned<Header[]>, stream: boolean): Output {
    return new Output(requestLine(method, target, "HTTP/1.1"), move(headers), stream, true, false);
}

export function answer(status: uint32, reason: string, headers: owned<Header[]>, stream: boolean, legacy: boolean): Output {
    return new Output(statusLine(status, reason, "HTTP/1.1"), move(headers), stream, false, legacy);
}

function chunk(bytes: Slice<uint8>): uint8[] {
    // The size of a nonempty list fits in eight hex digits.
    let prefix: uint8[10] = [0, 0, 0, 0, 0, 0, 0, 0, 13, 10];
    let start: uint32 = 8;
    let value = bytes.count;
    while (value > 0) {
        start -= 1;
        prefix[start] = hexDigit(value % 16);
        value = value / 16;
    }
    return [...prefix.slice(start), ...bytes, 13, 10];
}

export class Payload {
    private readonly chunked: boolean;
    private readonly bounded: boolean;
    private remaining: uint64;
    private ended: boolean;

    constructor(chunked: boolean, length: uint64 | null) {
        this.chunked = chunked;
        this.bounded = length !== null;
        this.remaining = length ?? 0;
        this.ended = false;
    }

    piece(this: mut<Payload>, bytes: owned<uint8[]>): uint8[] {
        if (this.ended) throw new Error("ERR_STREAM_WRITE_AFTER_END: HTTP output ended");
        if (this.bounded) {
            if (this.remaining < uint64(bytes.count)) throw new Error("ERR_HTTP_CONTENT_LENGTH_MISMATCH: Too many bytes");
            this.remaining -= uint64(bytes.count);
        }
        if (bytes.count > 0 && this.chunked) return chunk(bytes);
        return move(bytes);
    }

    end(this: mut<Payload>, trailers: Header[]): uint8[] {
        if (this.ended) throw new Error("ERR_STREAM_WRITE_AFTER_END: HTTP output ended");
        this.ended = true;
        if (this.remaining !== 0) throw new Error("ERR_HTTP_CONTENT_LENGTH_MISMATCH: Too few bytes");
        if (!this.chunked) return [];
        for (const entry of trailers) checkTrailer(entry.name);
        return headBytes("0", trailers);
    }
}

export async function send(
    connection: owned<Connection>, source: owned<AsyncSequence<uint8[]> | null>, chunked: boolean, length: uint64 | null
): Task<void> {
    let payload = new Payload(chunked, length);
    if (source !== null) {
        for await (const bytes of move(source)) {
            if (bytes.count > 0) await connection.upload(payload.piece(move(bytes)));
        }
    }
    const tail = payload.end([]);
    if (tail.count > 0) await connection.upload(move(tail));
}
