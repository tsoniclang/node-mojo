# node:fs/promises and node:timers/promises

The target provides [loop operations](https://github.com/tsoniclang/tsonic-mojo/blob/main/docs/design/lld/05-tasks-and-threads.md#9-results-from-other-threads).
A native function receives the loop, then any mutable `Defaultable` state,
before its declared inputs. A library thread sends a result through the
single sender from `pending.sender(loop)`. Descriptor waits use
`loop.readable` or `loop.writable`.

| Module | Design |
| --- | --- |
| `node:fs/promises` | `fs/promises.ts` returns the native task directly when no validation or conversion is needed. Otherwise it validates inside the task and awaits the native result. The starters in `fs/promises.mojo` submit work through `loop.work`. The jobs call the file primitives or `CopyPolicy.run`. Close temporary handles before completing. Report the same codes as synchronous calls except for the [direct copy of a dangling link](fs.md#directory-and-copy-policies). With `throwIfNoEntry` false, `lstat` returns null on ENOENT and rejects ENOTDIR. The task `stat` takes only a path. |
| `node:timers/promises` | `setTimeout` accepts each uint32 delay and returns a task backed by `loop.sleep`. No thread sleeps for it. |

## events/wake

The portable `Wake` class in node-js `src/events/wake.ts` owns the
semantics. A wake before a wait stays pending and repeated wakes coalesce.
A second outstanding wait fails in its task with `ERR_INVALID_STATE`.
Cancelling the wait removes only that registration and allows another wait.
No payload goes through Wake. A same-thread native wait uses `Signal(loop)`,
takes `signal.pending()` once and calls `signal.wake(loop)`. Delivery takes
place on the next loop turn without a descriptor or inbox.

## File work and effects

A native starter has no validation or blocking operation before it returns.
It submits an owned work item through the loop of the calling thread and
returns its `Pending` directly. It can run on any thread because each
thread owns its loop. Submission has no synchronous error channel. An
invalid argument fails inside the task. All other errors, including a
worker's coded system error, travel through the result. Each job owns its inputs,
including the bytes of `writeFile` if the caller stops waiting. A [handle job](fs.md#file-handles) also keeps a
reference to the open descriptor until completion. Move an owned input
once. A worker holds no program loan, calls no program code and never uses
a loop. A cancelled wait releases any late result, including an opened
descriptor. Tests separate the call from awaiting a failure.

## Directory entries

One pool job reads a directory with the synchronous `directoryKinds`
primitive. A private native `DirectoryPage` in `fs/promises` owns the
parallel name and kind lists until the caller takes them. Its two
mutating methods exchange the owned list with an empty list. These
moves use no system call, keep no input and cannot fail. Each page
belongs to one thread at a time and can be moved between threads.
The worker closes the directory before publishing a result. A
cancelled iteration drops all unused data and leaves no descriptor
open. The caller makes a `Dirent` for each name and kind in order.
