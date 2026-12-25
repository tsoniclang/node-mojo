# node:worker_threads

The [common worker_threads contract](https://github.com/tsoniclang/node-js/blob/main/docs/host/worker_threads.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/worker_threads` of node-js.

## Independent entries

`src/worker_threads.ts` owns the public handles and their aliases.
`src/worker_threads/options.ts` owns option conversion.
`src/worker_threads/native.ts` and `src/worker_threads/native.mojo`
own worker identity and endpoint state, with adjacent rules. A
filename denotes an independently built program. The same client
can take its built entry from argv. An unsupported form of filename
fails immediately. For a missing file deliver the asynchronous error
before exit. No listener runs until registration is complete.

## Messages

Use Linux Unix-domain socket pairs for the two ends of a channel.
A message contains a kind, a bounded length and exactly that many
UTF-8 or raw bytes. Preserve empty text separately from empty bytes.
Copy a lent source before returning. Nonblocking operations use the
shared descriptor waits. A transferred port moves its descriptor with
SCM_RIGHTS. Mark the sender closed only after transfer is accepted.
All aliases observe that transition. Release received descriptors on
an incomplete frame, a closed receiver or a failed conversion.

Queue delivery until start where required. Subscription changes affect
future calls, including nested dispatch. A final close detaches every
remaining registration and prevents later delivery. Broadcast sends
each other live endpoint of the same name a separate owned value.
Closing one receiver leaves other receivers and names independent.

## Native rules and proof

The worker can change only its own configured state. Reject changes of
program credentials and termination through process APIs from a worker.
Standard streams of a worker use the same lifetime rules as those of
a child. Identity and flag reads are total. Launch, transfer, runtime
communication and termination report their own errors. All aliases
belong to one loop. Cross-boundary values are owned, with no reference
to the caller's stack. An asynchronous main waits for the last message.

Check both directions, port transfer, cancellation, duplicate and late
close, copied bytes, text, broadcast, launch failure, streams, identity
and attempts to change main-process state.

## Native launch

The executable path is supplied by the caller, for example the current
program's second argv entry. Each worker costs a separate process with
no shared address space. Reuse child process setup and a private channel.
All descriptors use CLOEXEC except the one explicitly inherited at
launch. Before entering the program, restore CLOEXEC, hide the channel
number from its environment, set Linux PR_SET_PDEATHSIG to SIGKILL and
check the expected parent again to close the startup race. End when
the channel ends too. A grandchild inherits no channel. Terminate kills
without cleanup and its result reflects the native termination status.
The worker has a native stack. Reject any supplied V8 heap limit with
a specific unsupported-option error. Never accept an ineffective limit.

Queue a length prefix and payload under backpressure. Retain one owner
of a transferred port through partial writes. Check all split offsets
of a frame and its length, a slow receiver, parent death by SIGKILL,
an interrupted transfer, inheritance and termination.
