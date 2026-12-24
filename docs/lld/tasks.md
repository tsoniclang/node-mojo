# node:fs/promises and node:timers/promises

Not written. Both need the loop of the backend, whose API (`Pending`, `Sender`, blocking work on a thread of the runtime, timers, waiting for a descriptor, state of a library) the design of tsonic-mojo publishes next.

| Module | Design |
| --- | --- |
| `node:fs/promises` | `fs/promises.ts` checks the inputs inside the task, so that every error arrives in the task, and awaits the functions of `fs/promises.mojo`. Each of these runs the blocking function of the same name of `fs.mojo` on a thread of the runtime and gives its result or error to a `Pending`. The task owns the bytes of `writeFile` until the work is done, also if nobody waits for it any more. No library has a thread pool of its own. |
| `node:timers/promises` | `setTimeout` refuses a time above 2147483647 in the task, then awaits a timer of the loop. No thread sleeps for it. |
