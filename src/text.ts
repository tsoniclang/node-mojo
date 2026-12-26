// Encoding, decoding and the public option and result classes.
import { encodingOf } from "./text/label";
import { decodeWindows1252 } from "./text/singlebyte";
import { Utf16State, decodeUtf16, finishUtf16 } from "./text/utf16";
import { Utf8State, decodeUtf8, finishUtf8, addUtf8, utf8Width } from "./text/utf8";

export class TextEncodeIntoResult {
    readonly read: uint32;
    readonly written: uint32;

    constructor(read: uint32, written: uint32) {
        this.read = read;
        this.written = written;
    }
}

export class TextEncoder {
    readonly encoding: string;

    constructor() {
        this.encoding = "utf-8";
    }

    encode(text: string): uint8[] {
        return text.toBytes();
    }

    // Writes whole characters only. Both counts are byte counts.
    encodeInto(text: string, destination: mut<Slice<uint8>>): TextEncodeIntoResult {
        let written: uint32 = 0;
        let bytes: uint8[] = [];
        bytes.reserve(4);
        for (const c of text) {
            const width = utf8Width(c);
            if (destination.count - written < width) break;
            bytes.clear();
            addUtf8(bytes, c);
            for (const b of bytes) {
                destination[written] = b;
                written += 1;
            }
        }
        return new TextEncodeIntoResult(written, written);
    }
}

export class TextDecoderOptions {
    fatal: boolean | null;
    ignoreBOM: boolean | null;

    constructor() {
        this.fatal = null;
        this.ignoreBOM = null;
    }
}

export class TextDecodeOptions {
    stream: boolean | null;

    constructor() {
        this.stream = null;
    }
}

function encoding(label: string): string {
    const name = encodingOf(label);
    if (name === null) {
        throw new Error("ERR_INVALID_ARG_VALUE: RangeError for " + label +
            ". Supported encodings are utf-8, utf-16le, utf-16be and windows-1252.");
    }
    return name;
}

type Bytes = Utf8State | Utf16State | null;

function state(encoding: string): Bytes {
    if (encoding === "utf-8") return new Utf8State();
    if (encoding === "windows-1252") return null;
    return new Utf16State();
}

export class TextDecoder {
    readonly encoding: string;
    readonly fatal: boolean;
    readonly ignoreBOM: boolean;
    private bytes: Bytes;
    private started: boolean;

    constructor() {
        this.encoding = "utf-8";
        this.fatal = false;
        this.ignoreBOM = false;
        this.bytes = state(this.encoding);
        this.started = false;
    }

    constructor(label: string) {
        this.encoding = encoding(label);
        this.fatal = false;
        this.ignoreBOM = false;
        this.bytes = state(this.encoding);
        this.started = false;
    }

    constructor(label: string, options: TextDecoderOptions) {
        this.encoding = encoding(label);
        this.fatal = options.fatal ?? false;
        this.ignoreBOM = options.ignoreBOM ?? false;
        this.bytes = state(this.encoding);
        this.started = false;
    }

    decode(this: mut<TextDecoder>): string {
        const empty: uint8[] = [];
        return this.read(empty, false);
    }

    decode(this: mut<TextDecoder>, input: Slice<uint8>): string {
        return this.read(input, false);
    }

    decode(this: mut<TextDecoder>, input: Slice<uint8>, options: TextDecodeOptions): string {
        return this.read(input, options.stream ?? false);
    }

    private read(this: mut<TextDecoder>, input: Slice<uint8>, stream: boolean): string {
        let out: uint8[] = [];
        try {
            if (is<Utf8State>(this.bytes)) {
                decodeUtf8(this.bytes, input, this.fatal, out);
                if (!stream) finishUtf8(this.bytes, this.fatal, out);
            } else if (is<Utf16State>(this.bytes)) {
                decodeUtf16(this.bytes, input, this.encoding === "utf-16be", this.fatal, out);
                if (!stream) finishUtf16(this.bytes, this.fatal, out);
            } else decodeWindows1252(input, out);

            const first = !this.started;
            this.started = stream && (this.started || out.count !== 0);
            const strip = first && !this.ignoreBOM && out.count >= 3 && out[0] === 239 && out[1] === 187 && out[2] === 191;
            const offset: uint32 = strip ? 3 : 0;
            const text = string.fromBytes(out.slice(offset));
            if (text === null) throw new Error("ERR_ENCODING_INVALID: Invalid decoder output");
            return text;
        } catch (error) {
            this.bytes = state(this.encoding);
            this.started = false;
            throw move(error);
        }
    }
}
