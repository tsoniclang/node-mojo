# node:fs/promises and node:timers/promises

Not written. The forms of the backend are in tsonic-mojo, commit `5ef6f86`, part 5 section 9 and part 6 section 8: `loop.work(...)` with a struct that implements `Work`, `loop.sleep(nanoseconds)`, `loop.readable` and `loop.writable`, `Pending` with `sender()`, and state as a `mut state: S` input. The runtime files behind them (`loop`, `pool`, `task`) are not written yet.

| Module | Design |
| --- | --- |
| `node:fs/promises` | `fs/promises.ts` checks the inputs inside the task, so that every error arrives in the task, and awaits the functions of `fs/promises.mojo`. Each of these gives `loop.work` a struct that calls the blocking function of `fs.mojo`, `fsfile.mojo` or `fstree.mojo`. The task owns the bytes of `writeFile` until the work is done, also if nobody waits for it any more. No library has a thread pool of its own. |
| `node:timers/promises` | `setTimeout` refuses a time above 2147483647 in the task, then awaits `loop.sleep`. No thread sleeps for it. |

## internal/wake

Events and everything else that waits for something inside of the program use one internal module, `internal/wake`, with one class: `wait(): Task<void>` and `wake(): void`. No value goes through it, a `wake` before `wait` is kept, several count as one, there is at most one `wait` at a time, and closing the waiting task leaves the object usable. node-js declares it; this library waits for that declaration. Here it is a `Pending[NoneType]` that is completed on the same thread, without the inbox and without a descriptor. globals-mojo takes the same file.
