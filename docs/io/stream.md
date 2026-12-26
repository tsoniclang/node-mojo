# node:stream

The [common stream contract](https://github.com/tsoniclang/node-js/blob/main/docs/io/stream.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/stream` of node-js.

## Sources and sinks

Pin `src/stream.ts` and the following Tsonic modules under `src/stream`.
The contracts and endpoint ownership are common. Their tests use
both the public functions and calls through interfaces.

| Files | Decisions |
| --- | --- |
| `contracts.ts`, `endpoint.ts`, `values.ts`, `state.ts` | Interfaces, source and sink handles, shared errors and state |
| `readable.ts`, `readable-core.ts`, `sequence-source.ts` | Read queue, backpressure and sequence ownership |
| `writable.ts`, `writable-core.ts` | Write order, end and drain |
| `duplex.ts`, `pass-through.ts`, `transform/{core,stage,state}.ts` | Independent directions, transformation and flush |
| `pipeline.ts`, `composition.ts`, `completion.ts`, `promises.ts` | End, failure ordering, observer and close |
| `consumers.ts` | Join byte chunks and incrementally decode text |
| `platform.ts` | Adapt the native endpoint without consuming bytes in a readiness notification |

A read yields fresh bytes or null at EOF. Empty data is distinct from
EOF. A waiting reader keeps its registration until the wait settles and
releases it on failure, close or cancellation. A second read fails
without disturbing the first. Keep complete writes in order, stop
accepting writes at end, finish them before signaling completion.
Close cancels pending work. Pipelines take already constructed stages.
On failure, close all endpoints, including those whose transfers have
only just started. Collect transfer errors in link order. Prefer the
first error other than premature close. Cleanup still follows the
language rules when a close itself throws.

In `sequence-source.ts` the endpoint records premature close and discards
any buffered item under the lock. Outside the lock it releases its pump task,
then wakes demand and the reader. Mojo closes the task and its iterator at
release. The shared pump also checks the close before each pull and before
accepting the result so that an outstanding promise can end on JavaScript.

## Native endpoints

`src/stream/__init__.mojo` and `src/stream.rules.json` own the program's
default water marks. One Defaultable state per loop stores the two
uint32 values. Node 26.13.1 on Linux starts at 65536 bytes and 16
objects. Get and set pass uint32 directly. Neither operation can fail,
because all representable inputs are valid.

`src/stream/native.ts` implements handle adoption, take, ended, wait,
detach, pause, write, end and close for the shared platform adapter.
`src/stream/native.mojo` and `src/stream/native.rules.json` provide the
individual native operations. `src/stream/descriptor.mojo` owns the
descriptor lease and regular file jobs. Reuse the open flags, reads
and writes of `system/descriptor.mojo`. Each job receives a lease and values,
never a pointer to an owner on the loop. Mojo releases a value at
its last use. Keep the descriptor owner alive until after the system
call. A consuming worker calls a borrowed method on itself for all
I/O so that extracting a descriptor number cannot end its lease. A NativePort keeps the native
endpoint alive. An adopted
endpoint owns its close, a process stream wrapper only detaches.
Descriptor readiness uses the runtime, regular files use pool jobs and
an in-memory producer uses Signal. Readiness does not take data.

The endpoint belongs to its registering thread. Adoption, reading flags,
pausing, detaching, delivering a file result and marking the port closed
cannot fail. These operations only change local state and wake existing
waiters. A close releases its lease without reporting a destructor error.
Read, write and end check the port and report any earlier error, then
system failures including readiness registration. Deliver task failures
at await. No native operation borrows an input across a wait or executes
a listener.

## Descriptor lifetime

A NativeStream shares one owner through an ArcPointer. A NativePort
is explicitly copyable. Its native Adoption holds that stream, whether
the adoption owns its close, and its pause and closed flags. Access
stays on the registering loop. The descriptor owner keeps the lease
for socket I/O. Create owned sockets and pipes nonblocking, using `system/descriptor` for flags.
Never change O_NONBLOCK on a borrowed or inherited descriptor. Such
changes also affect other processes with the same open file.

For a borrowed nonregular input, poll with timeout zero before each read,
including retries after wakes. A pending reader uses loop.readable on an empty
pipe or socket. A paused reader waits on a Signal. The portable queue
already controls demand and the order of writers. The active writer
owns one byte array and its current offset. Advance by the count
actually accepted after each write. Retry EINTR. On EAGAIN await loop.writable. Blocking output on
an inherited descriptor retains its blocking behavior. Use MSG_NOSIGNAL from `system/write`
for socket writes and the shared pipe operation for other descriptors.
Complete the write task once for the entire operation.

An adoption can identify a borrowed standard descriptor from its live
lease without failure. Report input and output errors for these ports
to the process registry before returning the failure to the reader or
writer. A write which has to wait for readiness sends one drain notice
after the last byte is accepted. Ordinary writes send no drain. Socket
and file owners use their own error paths. No callback runs with a
borrow of the port or a lock on stream state.

Close marks the adoption closed before calling loop.interrupt for a
pending descriptor wait. The loop detaches both directions. A wake
can indicate progress, cancellation or neither. Recheck closed before
retrying, including when closing one direction wakes the other.
Interrupted operations on a closed adoption report premature close.
A borrowed adoption leaves the descriptor open. Work on a regular file
runs in the pool with an owned reference. Defer the actual close until
the last such reference goes away, including after task cancellation.

## Positions, limits and completion

Files inherited from a shell or a parent process share the open file
position. Use read and write on that position, including append mode.
Only an explicit starting position on an owned file selects pread or
pwrite. The `read_at` and `write_at` calls in `system/descriptor.mojo`
make that selection for both pool jobs and direct I/O. They return the
byte count or negative errno. The caller handles retry and readiness.
An inclusive end caps the next request on every descriptor, even a
pipe. Each read advances the position and reduces the remaining count
by the bytes returned. A regular file job
owns its byte array. A write job completes short writes in order.

After a caller consumes a chunk from a regular file opened by this stream,
start one more read in the existing slot. The slot holds at most one
pending job or one buffered result, bounded by the mark and remaining
range. Never read ahead when paused, closed, at the end of the range,
after EOF or an error, or on a supplied descriptor. A later read observes
the next bytes or the saved failure in order. The completed chunk is
returned even if the next job fails. A writer still waits for its own
completion. Cancel or release the read job as for an explicit read.

Both `deliver` and `takeBytes` finish a read in `_finishRead`.
Record EOF or retain the failure. For automatic close, interrupt a
live owned descriptor on the loop before releasing its lease. A
borrowed descriptor, manual close and the other half of a duplex
socket survive EOF. A failed file write uses the same automatic
close rule. Verify borrowed EOF and unchanged flags in
`test/native/stream.mojo`.

The Tsonic port owns one read task, separately from the native result
slot. Only the loop updates the slot. The task takes an adoption and
the descriptor lease, never the owning port. It awaits the pool job,
delivers bytes, EOF or an error and wakes the current signal. A reader
only waits on the signal. Canceling a reader detaches its wait. A later
reader takes the result or joins the same task. Closing the stream
releases the task while the pool still owns the active descriptor.
No worker touches the slot or calls back into Tsonic.

## Checks

`test/platform/stream-release.ts` drops a read and checks that the next
reader receives the first item. Drop a queued write under backpressure
and a completion waiter. Check the surviving byte order and EOF. A
released active transform detaches its listener and fails completion.
`test/platform/writer-release.ts` checks the same ownership rules for
a blocked sink and an ordered writer. Drop the first end while it waits
behind a write. The stream, the active operation and all other waiters
must observe premature close on both a sink and a transform.

The shared `stream/break.ts` checks generator cleanup after one item and
during a pending pull. Closing must neither deliver the item nor pull again.

Exercise empty chunks, busy reads, close before wake, early sequence
exit, writes blocked on a slow sink, final flush, an error in the
transform callback, completed pipelines, a sink failure and a borrowed process
descriptor still usable after closing a wrapper.

In both builds and with thread checking, write 1 MiB to a pipe
with a slow reader. Read terminal and regular file input. Close during
a pending read and a pending write. Close during a slow pool job and
open a new file before completion. Its descriptor cannot be the one
still held by the job. Verify that no borrowed descriptor flag changes.
Read from a redirected file and pass the remaining position to cat.
Verify no byte is repeated and check append redirection. Cancel a
regular file read before delivery and resume with a second read.
Use `test/native/stream.mojo` for direct descriptor and loop checks
and installed clients for cancellation and borrowed files.

### Files of stream

- `src/stream/__init__.mojo`
- `src/stream/completion.ts`
- `src/stream/composition.ts`
- `src/stream/consumers.ts`
- `src/stream/contracts.ts`
- `src/stream/descriptor.mojo`
- `src/stream/duplex.ts`
- `src/stream/endpoint.ts`
- `src/stream/native.mojo`
- `src/stream/native.rules.json`
- `src/stream/native.ts`
- `src/stream/pass-through.ts`
- `src/stream/pipeline.ts`
- `src/stream/platform.ts`
- `src/stream/promises.ts`
- `src/stream/readable-core.ts`
- `src/stream/readable.ts`
- `src/stream/sequence-source.ts`
- `src/stream/state.ts`
- `src/stream/transform/core.ts`
- `src/stream/transform/stage.ts`
- `src/stream/transform/state.ts`
- `src/stream/values.ts`
- `src/stream/writable-core.ts`
- `src/stream/writable.ts`
- `src/stream.rules.json`
- `src/stream.ts`
