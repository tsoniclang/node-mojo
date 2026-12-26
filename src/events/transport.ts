import { EventSubscription } from "../events";

declare class NativeTurn implements ImplicitlyCopyable {
    private constructor();
}

declare function nativeTurn(handler: owned<() => void>): NativeTurn;
declare function nativeRefresh(turn: NativeTurn): void;
export declare function uncaught(error: Error): void;
declare function nativeCancel(turn: NativeTurn): void;

export class Entry<F> {
    readonly id: Atomic<uint64>;
    readonly handler: F;

    constructor(handler: owned<F>) {
        this.id = new Atomic<uint64>(0);
        this.handler = move(handler);
    }
}

class List<F> {
    entries: Shared<Entry<F>>[];
    next: uint64;

    constructor() {
        this.entries = [];
        this.next = 1;
    }
}

function detach<F>(list: Weak<Mutex<List<F>>>, id: uint64): void {
    const live = list.upgrade();
    if (live === null) return;
    let removed: Shared<Entry<F>> | null = null;
    {
        using guard = live.value.lock();
        for (let i: uint32 = 0; i < guard.value.entries.count; i += 1) {
            if (guard.value.entries[i].value.id.load() === id) {
                guard.value.entries[i].value.id.store(0);
                removed = guard.value.entries.remove(i);
                break;
            }
        }
    }
}

export class Listeners<F> implements Copyable {
    private readonly list: Shared<Mutex<List<F>>>;

    constructor() {
        this.list = new Shared<Mutex<List<F>>>(new Mutex<List<F>>(new List<F>()));
    }

    add(handler: owned<F>): origins<EventSubscription, handler> {
        const entry = new Shared<Entry<F>>(new Entry<F>(move(handler)));
        let id: uint64 = 0;
        {
            using guard = this.list.value.lock();
            id = guard.value.next;
            guard.value.next += 1;
            entry.value.id.store(id);
            guard.value.entries.add(move(entry));
        }
        const weak = this.list.weak();
        return new EventSubscription(move((): void => { detach<F>(weak, id); }));
    }

    clear(): void {
        let entries: Shared<Entry<F>>[] = [];
        {
            using guard = this.list.value.lock();
            entries = replace(guard.value.entries, []);
        }
        for (const entry of entries) entry.value.id.store(0);
    }

    snapshot(): Shared<Entry<F>>[] {
        using guard = this.list.value.lock();
        let result: Shared<Entry<F>>[] = [];
        for (const entry of guard.value.entries) result.add(copy(entry));
        return move(result);
    }
}

export function emitError(list: Listeners<(error: Error) => void>, error: Error): boolean {
    let delivered = false;
    for (const entry of list.snapshot()) {
        if (entry.value.id.load() === 0) continue;
        delivered = true;
        try { entry.value.handler(error); }
        catch (failure) { uncaught(failure); }
    }
    return delivered;
}

export function emitUncaught(list: Listeners<(error: Error) => void>, error: Error): void {
    if (!emitError(list, error)) uncaught(error);
}

class Job {
    readonly work: Task<void>;
    readonly failure: ((error: Error) => void) | null;

    constructor(work: owned<Task<void>>, failure: owned<((error: Error) => void) | null>) {
        this.work = move(work);
        this.failure = move(failure);
    }
}

class Result {
    readonly id: uint64;
    error: Error | null;

    constructor(id: uint64, error: owned<Error | null>) {
        this.id = id;
        this.error = move(error);
    }
}

class Batch {
    token: NativeTurn | null;
    closed: boolean;
    jobs: Map<uint64, Job>;
    next: uint64;
    settled: Result[];

    constructor() {
        this.token = null;
        this.closed = false;
        this.jobs = new Map<uint64, Job>();
        this.next = 0;
        this.settled = [];
    }
}

function retire(group: Shared<Mutex<Batch>>): void {
    let ready: Result[] = [];
    {
        using guard = group.value.lock();
        ready = replace(guard.value.settled, []);
    }
    for (let i: uint32 = 0; i < ready.count; i += 1) {
        let job: Job | null = null;
        {
            using guard = group.value.lock();
            job = guard.value.jobs.remove(ready[i].id);
        }
        const error = replace(ready[i].error, null);
        if (job === null || error === null) continue;
        if (job.failure === null) throw move(error);
        job.failure(error);
    }
    using guard = group.value.lock();
    const token = guard.value.token;
    if (guard.value.closed && guard.value.jobs.count === 0 && token !== null) nativeCancel(token);
}

async function watch(
    task: owned<Task<void>>, owner: owned<Weak<Mutex<Batch>>>, id: uint64
): Task<void> {
    let error: Error | null = null;
    try { await move(task); }
    catch (failure) { error = move(failure); }
    const group = owner.upgrade();
    if (group === null) return;
    using guard = group.value.lock();
    guard.value.settled.add(new Result(id, move(error)));
    const token = guard.value.token;
    if (token !== null) nativeRefresh(token);
}

class Source {
    active: Weak<Mutex<Batch>> | null;

    constructor() {
        this.active = null;
    }

    current(this: mut<Source>): Shared<Mutex<Batch>> {
        const weak = copy(this.active);
        if (weak !== null) {
            const live = weak.upgrade();
            if (live !== null) return move(live);
        }
        const batch = new Shared<Mutex<Batch>>(new Mutex<Batch>(new Batch()));
        const owner = copy(batch);
        const token = nativeTurn(move((): void => { retire(owner); }));
        {
            using guard = batch.value.lock();
            guard.value.token = token;
        }
        this.active = batch.weak();
        return move(batch);
    }
}

export class Deliveries {
    private readonly source: Mutex<Source>;

    constructor() {
        this.source = new Mutex<Source>(new Source());
    }

    start(task: owned<Task<void>>, failure: owned<((error: Error) => void) | null>): void {
        const group = this.current();
        let id: uint64 = 0;
        {
            using guard = group.value.lock();
            id = guard.value.next;
            guard.value.next += 1;
        }
        const work = watch(move(task), group.weak(), id);
        using guard = group.value.lock();
        guard.value.jobs.set(id, new Job(move(work), move(failure)));
    }

    private current(): Shared<Mutex<Batch>> {
        using guard = this.source.lock();
        return guard.value.current();
    }

    private stop(cancel: boolean): void {
        using source = this.source.lock();
        const weak = replace(source.value.active, null);
        if (weak === null) return;
        const group = weak.upgrade();
        if (group === null) return;
        using guard = group.value.lock();
        guard.value.closed = true;
        const token = guard.value.token;
        if (token !== null) {
            if (cancel) nativeCancel(token);
            else nativeRefresh(token);
        }
    }

    close(): void {
        this.stop(false);
    }

    @drop
    release(this: mut<Deliveries>): void {
        // No call or suspension holds the private locks across source release.
        try { this.stop(true); } catch { }
    }
}
