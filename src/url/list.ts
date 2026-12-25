// Owns the changes of the list of a URLSearchParams.
import { leadSurrogate } from "../text/utf16";
import { URLSearchParamsEntry } from "./query";

export function removeName(list: mut<URLSearchParamsEntry[]>, name: string): void {
    let i: uint32 = 0;
    while (i < list.count) {
        if (list[i].name === name) list.remove(i);
        else i += 1;
    }
}

// Gives the first entry of the name the value and removes the others. Without one, it appends.
export function setName(list: mut<URLSearchParamsEntry[]>, name: string, value: string): void {
    let found = false;
    let i: uint32 = 0;
    while (i < list.count) {
        if (list[i].name !== name) {
            i += 1;
        } else if (!found) {
            list[i] = new URLSearchParamsEntry(name, value);
            found = true;
            i += 1;
        } else {
            list.remove(i);
        }
    }
    if (!found) list.add(new URLSearchParamsEntry(name, value));
}

// The first unit of UTF-16 of a character, then the character, order texts as JavaScript does.
function order(c: uint32): uint64 {
    const unit = c < 0x10000 ? c : leadSurrogate(c);
    return (uint64(unit) << 32) | uint64(c);
}

function comesBefore(a: string, b: string): boolean {
    let left = a.start;
    let right = b.start;
    while (left !== a.end && right !== b.end) {
        const first = order(left.code ?? 0);
        const second = order(right.code ?? 0);
        if (first !== second) return first < second;
        left = left.next() ?? a.end;
        right = right.next() ?? b.end;
    }
    return left === a.end && right !== b.end;
}

// By name, in the order of the units of UTF-16. Entries of one name keep their order.
export function sortByName(list: mut<URLSearchParamsEntry[]>): void {
    for (let i: uint32 = 1; i < list.count; i += 1) {
        let j = i;
        while (j > 0 && comesBefore(list[j].name, list[j - 1].name)) {
            list.exchange(j, j - 1);
            j -= 1;
        }
    }
}
