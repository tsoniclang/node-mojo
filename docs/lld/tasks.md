# node:fs/promises and node:timers/promises

The target provides [loop operations](https://github.com/tsoniclang/tsonic-mojo/blob/main/docs/design/lld/05-tasks-and-threads.md#9-results-from-other-threads).
A native function receives the loop, then any mutable `Defaultable` state,
before its declared inputs. A library thread sends a result through the
single sender from `pending.sender(loop)`. Descriptor waits use
`loop.readable` or `loop.writable`.

| Module | Design |
| --- | --- |
| `node:fs/promises` | `fs/promises.ts` checks the inputs inside the task, so that every error arrives in the task, and awaits the functions of `fs/promises.mojo`. Each of these gives `loop.work` a struct that calls the blocking function of `fs/__init__.mojo`, `fsfile.mojo` or `fstree.mojo`. The task owns the bytes of `writeFile` until the work is done, also if nobody waits for it any more. Close temporary handles before completing. Report the same codes as the synchronous calls. The target owns the pool. |
| `node:timers/promises` | `setTimeout` refuses a time above 2147483647 in the task, then awaits `loop.sleep`. No thread sleeps for it. |

## internal/wake

The portable `Wake` class in node-js `src/internal/wake.ts` owns the
semantics. A wake before a wait stays pending and repeated wakes coalesce.
A second outstanding wait fails in its task with `ERR_INVALID_STATE`.
Cancelling the wait removes only that registration and allows another wait.
No payload goes through Wake. A same-thread native wait uses `Signal(loop)`,
takes `signal.pending()` once and calls `signal.wake(loop)`. Delivery takes
place on the next loop turn without a descriptor or inbox.
