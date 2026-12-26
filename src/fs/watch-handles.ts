import { Deliveries, Listeners } from "../events/transport";
import { NativeWatch, watchClose, watchClosed } from "./inotify";
import { WatchEvent } from "./stats";

export class Source {
    readonly watch: NativeWatch;
    readonly changes: Listeners<(event: WatchEvent) => void>;
    readonly errors: Listeners<(error: Error) => void>;
    readonly pending: Deliveries;

    constructor(watch: NativeWatch) {
        this.watch = watch;
        this.changes = new Listeners<(event: WatchEvent) => void>();
        this.errors = new Listeners<(error: Error) => void>();
        this.pending = new Deliveries();
    }

    close(): void {
        if (watchClosed(this.watch)) return;
        watchClose(this.watch);
        this.pending.close();
        this.changes.clear();
        this.errors.clear();
    }

    @drop
    release(this: mut<Source>): void {
        try { this.close(); } catch { }
    }
}

export class FSWatcherHandle {
    readonly source: Shared<Source>;

    constructor(watch: NativeWatch) {
        this.source = new Shared<Source>(new Source(watch));
    }
}
