declare function writeDescriptor(descriptor: int32, text: string): void;
declare function programArguments(): string[];
declare function workingFolder(): string;
declare function variable(name: string): string | null;
declare function onFirstThread(): boolean;
declare function endProgram(code: int32): never;
declare function processNumber(): int32;

export class WriteStream {
    private readonly error: boolean;

    constructor(error: boolean) {
        this.error = error;
    }

    write(text: string): void { writeDescriptor(this.error ? 2 : 1, text); }
}

export function argv(): string[] { return programArguments(); }

export function cwd(): string { return workingFolder(); }

export function env(name: string): string | null { return variable(name); }

export function exit(code: int32): never {
    if (!onFirstThread()) {
        throw new Error("ERR_WORKER_UNSUPPORTED_OPERATION: Only the first thread of the program can end it");
    }
    endProgram(code);
}

export function pid(): int32 { return processNumber(); }

export function platform(): string { return "linux"; }

export function stderr(): WriteStream { return new WriteStream(true); }

export function stdout(): WriteStream { return new WriteStream(false); }
