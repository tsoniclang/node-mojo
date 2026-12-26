# node:worker_threads

The [common worker_threads contract](https://github.com/tsoniclang/node-js/blob/main/docs/host/worker_threads.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/worker_threads` of node-js.

## Independent entries

`src/worker_threads.ts` owns the public handles and their aliases.
`src/worker_threads/options.ts` owns option conversion.
The public wrapper and options are pinned from node-js. `platform.ts`
supplies the operations of the wrapper. `native.ts` and `native.mojo`
own worker identity and endpoint state, with adjacent rules. A
filename denotes an independently built program. The same client
can take its built entry from argv. An unsupported form of filename
fails immediately. For a missing file deliver the asynchronous error
before exit. No listener runs until registration is complete.

## Messages

Use a Unix-domain socket pair for the two ends of each channel on Linux and macOS.
A message starts with a one-byte kind and a four-byte little-endian length.
The payload has that many UTF-8 or raw bytes. Empty text, empty bytes and null have distinct kinds.
Copy a lent source before returning. Nonblocking operations use the
shared descriptor waits. A transferred port moves its descriptor with
SCM_RIGHTS. Mark the sender closed only after transfer is accepted.
All aliases observe that transition. Release received descriptors on
an incomplete frame, a closed receiver or a failed conversion.

Queue delivery until start where required. Subscription changes affect
future calls, including nested dispatch. A final close detaches every
remaining registration and prevents later delivery. A broadcast sends
a separate owned value to each started receiver of the same name except the sender.
Closing one receiver leaves other receivers and names independent.

## Native rules and proof

The worker can change only its own configured state. Reject changes of
program credentials and termination through process APIs from a worker.
Standard streams of a worker use the same lifetime rules as those of
a child. Stored identity and flag reads are total. Launch, transfer, runtime
communication and termination report their own errors. All aliases
belong to one loop. Cross-boundary values are owned, with no reference
to the caller's stack. An asynchronous main waits for the last message.

A broadcast reaches channels in the same process. Each Mojo worker
is a separate process, so use a port to reach another worker. Worker
`ref()` and `unref()` have no effect here. A worker alone never keeps
the program running.

Check both directions, port transfer, cancellation, duplicate and late
close, copied bytes, text, broadcast, launch failure, streams, identity
and attempts to change main-process state.

## Native launch

The executable path is supplied by the caller, for example the current
program's second argv entry. Each worker costs a separate process with
no shared address space. Reuse child process setup and a private channel.
All descriptors use CLOEXEC except the one explicitly inherited at
launch. The parent passes its PID and the channel number in two private
environment entries. On first use, compare the declared parent with
getppid and the Unix socket credentials. A grandchild of the original
parent cannot become its worker through inherited strings. On Linux use SO_PEERCRED and set
PR_SET_PDEATHSIG to SIGKILL. On macOS use LOCAL_PEERPID and a
DISPATCH_PROC_EXIT source on the parent PID. A native callback on a
system queue ends the worker even if its application loop is busy.
After installing the monitor, compare getppid again,
restore CLOEXEC and remove the two entries. End immediately on loss of the verified
parent. The parent's existing exit hook terminates live workers.
Until a worker first uses the module, killing its parent from outside
can leave that worker running. The parent always obtains the exit from
the child status monitor. A copied channel cannot postpone the exit.
Reject nonempty VM flags or explicit isolate limits. The host owns
the process stack and heap. A completed termination returns the worker
exit result, with 1 for an explicit stop. A subsequent termination fails.

Queue a length prefix and payload under backpressure. Retain one owner
of a transferred port through partial writes. Check all split offsets
of a frame and its length, a slow receiver, parent death by SIGKILL,
an interrupted transfer, inheritance and termination.

## Owners

`src/system/worker.mojo` owns the identity check. The `Parent` trait selects
peer identification and parent monitoring in `system/parent_linux.mojo` or `system/parent_macos.mojo`
at compile time. The program's
ordinary status and error handlers stay in `events/registry.mojo`.
Use their existing tickets for local message, close and error delivery.
Each endpoint has a private key. Snapshot registered handlers before
calling them and release them on close, transfer or shutdown. Avoid
duplicate readers when a parent port has more than one wrapper.

`worker_threads/frames.mojo` owns framing and byte positions. At compile
time the `Socket` trait selects `worker_threads/linux.mojo` or `worker_threads/macos.mojo`
for socketpair, sendmsg and recvmsg. Each host uses its own msghdr,
SOL_SOCKET and ancillary layout for SCM_RIGHTS. A frame carrying a port
sends its descriptors with its first byte. The first descriptor is the
port itself. The rest belong to its unread input and unsent output.
`worker_threads/descriptor.mojo` owns an attached descriptor until transfer. Never reuse a descriptor number in a
delayed callback. A transfer keeps the actual descriptor until a byte
of its header is sent. On Linux receive with MSG_CMSG_CLOEXEC
and send with MSG_NOSIGNAL. On macOS use the native MSG_NOSIGNAL value, mark both ends
nonblocking and close-on-exec and set FD_CLOEXEC on each received
descriptor before publication. Reject truncated control records and
more than 253 port descriptors per frame. On macOS append a pipe writer
after the port descriptors and close it on receipt, outside the wire table.
Keep the sender's port references in a one-shot read handler until pipe EOF
so the kernel cannot discard their unread data in transit. Close every delivered descriptor
on failure. Read only the
remaining bytes of the current header or payload. The next message
always begins at a header boundary. `worker_threads/ports.ts` owns
read and write waits, dispatch and the listener adapters. It shares
one native port implementation with broadcast receivers and worker
messages. A broadcast has a distinct local receiver under its own name
and skips the sender. A channel with no listeners does not buffer a
history of broadcasts.

The five-byte header counts only the payload. In a frame carrying a port,
insert the following fields before the payload. All counts and offsets
are little-endian uint32. Send the input byte count and input bytes,
the output byte count and output bytes, then a table count and that
many offsets. The count must be one less than the descriptor count.
Entry i describes descriptor i + 1. Initial 0xffffffff entries belong to
the input. Other entries are nondecreasing offsets strictly inside the
output. Equal offsets send their descriptors together.

`take_state` snapshots the undelivered input, the unsent output in FIFO
order and duplicates the descriptors that remain. Frames already in
dispatch stay with their listeners. The original endpoint retires only
after the carrier accepts the transfer. A second transfer uses only the
remaining bytes and rebases the offsets. `start_with_state` restores the
reader and the pending output. Resume writing before calling the new
listener, independently of the reader. Neither owner waits for the
peer to consume any bytes during handoff.

`worker_threads/worker.ts` owns launch, stream selection, initial data,
online and exit delivery. Use the child launch object and a single
file action for the child channel. The parent first sends worker data,
with a distinct tag for null. The first parentPort or workerData access receives it
before dispatching messages. Subsequent reads return the data by value.
Startup polls synchronously for that frame. Later transfers yield to the loop on backpressure.
A port reader and a process monitor use the source watcher. A pending
write uses background dispatch. A reset at the start of a frame is EOF.
Within the frame it signals an incomplete message. EPIPE and ECONNRESET
while writing end the send direction and dispose of any transfer,
without a message error. Each further post consumes its transferred
port without writing. Only the reader consumes inbound messages.
A write cannot close the reader or start it. An unstarted message
port keeps queued input until start, listener registration or close.
Replies made from a listener leave the outer delivery in control.
Once the process exits, drain the started reader until no bytes
remain immediately available. Close the port and obtain the process
status before dispatching exit, so a reply during delivery still
reaches the send operation. An inherited channel cannot delay exit.

The worker and its descriptors are local to that loop. Platform calls
that read stored fields cannot fail. Launch, descriptor operations,
startup, waiting, dispatch, conversion and close can fail. Report
unexpected system errors with the saved system code.

The common `worker_threads/final.ts` client checks 1,000 messages before
exit, a child that never reads its input and a send after peer close.
Answer 100 successive messages in order from a worker and a channel
whose peer has closed. Include a post before the receiving port starts.
Check both final counts at exit or close over 200 runs.
`test/platform/worker-limits.ts` checks isolate limits, inheritance and parent loss.
For ordinary exit and SIGKILL it reads the worker PID and checks that
the worker is absent or a zombie within the same deadline on either host.
Check the frame and transfer boundary in `test/native/frames.mojo`.

### Worker input

When requested, the parent owns the input pipe to this worker. Calling
`end()` delivers EOF to the child. This pipe is never a process-wide
standard stream. Keep the shared output readers separate from that
owned input.

### Files of worker_threads

- `src/worker_threads.ts`
- `src/worker_threads/__init__.mojo`
- `src/worker_threads/frames.mojo`
- `src/worker_threads/descriptor.mojo`
- `src/worker_threads/linux.mojo`
- `src/worker_threads/macos.mojo`
- `src/worker_threads/native.mojo`
- `src/worker_threads/native.rules.json`
- `src/worker_threads/native.ts`
- `src/worker_threads/options.ts`
- `src/worker_threads/platform.ts`
- `src/worker_threads/ports.ts`
- `src/worker_threads/worker.ts`
