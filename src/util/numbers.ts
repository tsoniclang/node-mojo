export function inspectNumber(value: float64, separator: boolean): string {
    if (value !== value) return "NaN";
    const posInf: float64 = 1.0 / 0.0;
    const negInf: float64 = -1.0 / 0.0;
    if (value === posInf) return "Infinity";
    if (value === negInf) return "-Infinity";
    if (value === 0.0) {
        if (1.0 / value === negInf) return "-0";
        return "0";
    }
    const raw: string = `${value}`;
    if (!separator) return raw;
    return groupedNumber(raw);
}

export function decimal(text: string): float64 {
    const bytes: uint8[] = text.toBytes();
    const n: uint32 = uint32(bytes.count);
    const start: uint32 = skipWhitespace(bytes, 0);
    if (start === n) return 0.0;
    const tokenStart: uint32 = start;
    let pos: uint32 = start;
    let negative: boolean = false;
    let signed: boolean = false;
    if (bytes[pos] === 43 || bytes[pos] === 45) {
        negative = bytes[pos] === 45;
        signed = true;
        pos += 1;
        if (pos === n) return 0.0 / 0.0;
    }
    if (!signed && bytes[pos] === 48 && pos + 1 < n) {
        const tag: uint8 = bytes[pos + 1];
        if (tag === 120 || tag === 88) return parseRadixWhole(bytes, pos + 2, 16);
        if (tag === 98 || tag === 66) return parseRadixWhole(bytes, pos + 2, 2);
        if (tag === 111 || tag === 79) return parseRadixWhole(bytes, pos + 2, 8);
    }
    if (isInfinityAt(bytes, pos, n)) {
        if (skipWhitespace(bytes, pos + 8) === n) {
            if (negative) return -1.0 / 0.0;
            return 1.0 / 0.0;
        }
        return 0.0 / 0.0;
    }
    const endInt: int32 = scanDecimalToken(bytes, pos, n);
    if (endInt < 0) return 0.0 / 0.0;
    const end: uint32 = uint32(endInt);
    if (skipWhitespace(bytes, end) !== n) return 0.0 / 0.0;
    const value: float64 | null = float64.parse(sliceText(bytes, tokenStart, end));
    return value ?? (0.0 / 0.0);
}

export function integerPrefix(text: string): float64 {
    const bytes: uint8[] = text.toBytes();
    const n: uint32 = uint32(bytes.count);
    let pos: uint32 = skipWhitespace(bytes, 0);
    if (pos >= n) return 0.0 / 0.0;
    let negative: boolean = false;
    if (bytes[pos] === 43 || bytes[pos] === 45) {
        negative = bytes[pos] === 45;
        pos += 1;
        if (pos >= n) return 0.0 / 0.0;
    }
    let radix: uint32 = 10;
    if (bytes[pos] === 48 && pos + 1 < n) {
        const tag: uint8 = bytes[pos + 1];
        if (tag === 120 || tag === 88) {
            radix = 16;
            pos += 2;
        }
    }
    let result: float64 = 0.0;
    let any: boolean = false;
    const base: float64 = float64(radix);
    while (pos < n) {
        const d: int32 = digitValue(bytes[pos]);
        if (d < 0 || d >= int32(radix)) break;
        result = result * base + float64(d);
        any = true;
        pos += 1;
    }
    if (!any) return 0.0 / 0.0;
    if (negative) return -result;
    return result;
}

export function floatingPrefix(text: string): float64 {
    const bytes: uint8[] = text.toBytes();
    const n: uint32 = uint32(bytes.count);
    const tokenStart: uint32 = skipWhitespace(bytes, 0);
    if (tokenStart >= n) return 0.0 / 0.0;
    let pos: uint32 = tokenStart;
    let negative: boolean = false;
    if (bytes[pos] === 43 || bytes[pos] === 45) {
        negative = bytes[pos] === 45;
        pos += 1;
        if (pos >= n) return 0.0 / 0.0;
    }
    if (isInfinityAt(bytes, pos, n)) {
        if (negative) return -1.0 / 0.0;
        return 1.0 / 0.0;
    }
    const endInt: int32 = scanDecimalToken(bytes, pos, n);
    if (endInt < 0) return 0.0 / 0.0;
    const end: uint32 = uint32(endInt);
    const value: float64 | null = float64.parse(sliceText(bytes, tokenStart, end));
    return value ?? (0.0 / 0.0);
}

function groupedNumber(raw: string): string {
    const bytes: uint8[] = raw.toBytes();
    const n: uint32 = uint32(bytes.count);
    let start: uint32 = 0;
    if (n > 0 && bytes[0] === 45) {
        start = 1;
    }
    let exp: uint32 = n;
    let dot: uint32 = n;
    let i: uint32 = start;
    while (i < n) {
        const c: uint8 = bytes[i];
        if (c === 46 && dot === n) dot = i;
        if (c === 101 || c === 69) {
            exp = i;
            break;
        }
        i += 1;
    }
    const mantEnd: uint32 = exp;
    let intEnd: uint32 = mantEnd;
    let fracStart: uint32 = mantEnd;
    let hasDot: boolean = false;
    if (dot < mantEnd) {
        intEnd = dot;
        fracStart = dot + 1;
        hasDot = true;
    }
    let out: string[] = [];
    if (start === 1) out.add("-");
    i = start;
    while (i < intEnd) {
        const remaining: uint32 = intEnd - i;
        if (i > start && remaining % 3 === 0) out.add("_");
        out.add(sliceText(bytes, i, i + 1));
        i += 1;
    }
    if (hasDot) out.add(".");
    i = fracStart;
    while (i < mantEnd) {
        const offset: uint32 = i - fracStart;
        if (offset > 0 && offset % 3 === 0) out.add("_");
        out.add(sliceText(bytes, i, i + 1));
        i += 1;
    }
    if (exp < n) out.add(sliceText(bytes, exp, n));
    return out.join("");
}

function sliceText(bytes: uint8[], start: uint32, end: uint32): string {
    return string.fromBytes(bytes.slice(start, end)) ?? "";
}

function skipWhitespace(bytes: uint8[], start: uint32): uint32 {
    const n: uint32 = uint32(bytes.count);
    let pos: uint32 = start;
    while (pos < n) {
        const width: uint32 = whitespaceLength(bytes, pos);
        if (width === 0) break;
        pos += width;
    }
    return pos;
}

function whitespaceLength(bytes: uint8[], i: uint32): uint32 {
    const n: uint32 = uint32(bytes.count);
    const b0: uint8 = bytes[i];
    if (b0 === 9 || b0 === 10 || b0 === 11 || b0 === 12 || b0 === 13 || b0 === 32) {
        return 1;
    }
    if (i + 1 < n) {
        const b1: uint8 = bytes[i + 1];
        if (b0 === 194 && b1 === 160) return 2;
        if (i + 2 < n) {
            const b2: uint8 = bytes[i + 2];
            if (b0 === 226 && b1 === 128 &&
                ((b2 >= 128 && b2 <= 138) || b2 === 168 || b2 === 169 || b2 === 175)) {
                return 3;
            }
            if (b0 === 226 && b1 === 129 && b2 === 159) return 3;
            if (b0 === 227 && b1 === 128 && b2 === 128) return 3;
            if (b0 === 225 && b1 === 154 && b2 === 128) return 3;
            if (b0 === 239 && b1 === 187 && b2 === 191) return 3;
        }
    }
    return 0;
}

function decimalDigit(code: uint8): boolean {
    return code >= 48 && code <= 57;
}

function digitValue(code: uint8): int32 {
    if (code >= 48 && code <= 57) return int32(code) - 48;
    if (code >= 97 && code <= 102) return int32(code) - 87;
    if (code >= 65 && code <= 70) return int32(code) - 55;
    return -1;
}

function scanDecimalToken(bytes: uint8[], start: uint32, n: uint32): int32 {
    let pos: uint32 = start;
    let digits: boolean = false;
    while (pos < n && decimalDigit(bytes[pos])) {
        digits = true;
        pos += 1;
    }
    if (pos < n && bytes[pos] === 46) {
        pos += 1;
        while (pos < n && decimalDigit(bytes[pos])) {
            digits = true;
            pos += 1;
        }
    }
    if (!digits) return -1;
    if (pos < n && (bytes[pos] === 101 || bytes[pos] === 69)) {
        let expPos: uint32 = pos + 1;
        if (expPos < n && (bytes[expPos] === 43 || bytes[expPos] === 45)) {
            expPos += 1;
        }
        let expDigits: boolean = false;
        while (expPos < n && decimalDigit(bytes[expPos])) {
            expDigits = true;
            expPos += 1;
        }
        if (expDigits) pos = expPos;
    }
    return int32(pos);
}

function parseRadixWhole(bytes: uint8[], start: uint32, radix: uint32): float64 {
    const n: uint32 = uint32(bytes.count);
    let pos: uint32 = start;
    let result: float64 = 0.0;
    let any: boolean = false;
    const base: float64 = float64(radix);
    while (pos < n) {
        if (whitespaceLength(bytes, pos) !== 0) break;
        const d: int32 = digitValue(bytes[pos]);
        if (d < 0 || d >= int32(radix)) return 0.0 / 0.0;
        result = result * base + float64(d);
        any = true;
        pos += 1;
    }
    if (!any) return 0.0 / 0.0;
    if (skipWhitespace(bytes, pos) !== n) return 0.0 / 0.0;
    return result;
}

function isInfinityAt(bytes: uint8[], start: uint32, n: uint32): boolean {
    if (start + 8 > n) return false;
    return bytes[start] === 73 && bytes[start + 1] === 110 &&
        bytes[start + 2] === 102 && bytes[start + 3] === 105 &&
        bytes[start + 4] === 110 && bytes[start + 5] === 105 &&
        bytes[start + 6] === 116 && bytes[start + 7] === 121;
}
