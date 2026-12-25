declare function reportWarning(message: string, name: string): void;

export function emitWarning(message: string, name: string): void {
    reportWarning(message, name);
}
