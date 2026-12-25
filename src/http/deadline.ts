import { setTimeout, Timeout } from "../timers";

export class Deadline {
    private readonly timer: Mutex<Timeout | null>;

    constructor() { this.timer = new Mutex<Timeout | null>(null); }

    set(delay: uint32, fire: owned<() => void>): void {
        this.stop();
        if (delay === 0) return;
        const timer = setTimeout(move(fire), delay);
        using guard = this.timer.lock();
        guard.value = move(timer);
    }

    touch(): void {
        using guard = this.timer.lock();
        if (guard.value !== null) guard.value.refresh();
    }

    stop(): void {
        using guard = this.timer.lock();
        const timer = replace(guard.value, null);
        if (timer !== null) timer.close();
    }

    @drop
    release(this: mut<Deadline>): void {
        try { this.stop(); } catch {}
    }
}
