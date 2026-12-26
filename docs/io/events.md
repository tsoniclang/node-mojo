# node:events

The [common events contract](https://github.com/tsoniclang/node-js/blob/main/docs/io/events.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/events` of node-js.

## Listener ownership

Take `src/events.ts` and `src/events/wake.ts` from the reference.
An individual registration owns its closure. The EventEmitter keeps
ordered registrations and dispatches a snapshot. Remove a once listener
before calling it, including on a nested emit. Removal detaches now,
but a running listener remains alive until its invocation returns or
throws. Invoke outside the storage lock. A release error follows the
listener error path. The last holder ends the callback exactly once.
A subscription owns its removal function and makes close idempotent.
A native source checks that a registration is still live before delivery.
After subscription close it starts no call, even if an earlier listener
closed the subscription during that dispatch. The portable emitter
retains its Tsonic snapshot as specified by the common contract.

The emitter acquires one shared snapshot for the whole dispatch and
borrows each registration from it. Consecutive emissions reuse it until
a registration changes. Nested delivery gets the current list while
an earlier call retains the prior snapshot.

`once` installs one named listener. Its guard detaches it on completion or cancellation.
`on` owns its queue and detaches on return, failure and early close.
No native event queue duplicates the payload store. The warning on a
listener count over the configured limit uses `src/events/warning.ts`
to enqueue the same record as node:process. The writer runs on the
program thread before added warning listeners. Enqueuing consumes the
four owned fields and only schedules a turn, so it cannot fail. The
writer can report a write error when that turn runs.

## Wake and task completion

`src/events/__init__.mojo` establishes the package.
`src/events/wake.mojo` and `src/events/wake.rules.json` implement the
[pending wait](tasks.md#eventswake). Copies of the handle share the same
Signal. The [shared signal adapter](../HLD.md#2-shared-files) takes care
of nativeSignal, nativeWait and nativeWake. Only the private factory
constructs a signal. The network and stream modules can use the
same exports without constructing a Wake. The native `NativeSignal`
implements `Identifiable` through the
Signal token, including both slot and turn. The creator, waiter and
waker are limited to the program thread, so their tokens share a loop.
The private creator constructs it on the current loop and the
only waiter takes its pending value. A wake before attachment stays
in the Tsonic state. Registration, wake and release are total under
that protocol. Only the owner loop can change the Signal. The
Tsonic guard unregisters the matching waiter even on cancellation.

## Transport delivery

`src/events/transport.ts` is the common owner of transport registrations
and delivery tasks. It serves net, TLS, dgram, HTTP, HTTPS, HTTP/2,
workers and child processes. Take a snapshot under the storage lock,
then release it before testing the live flag and invoking each handler.
A remover holds a weak reference to its list. Internal back references
to the source must also be weak. A reconnectable source preserves
listener registrations across close.

`dispatch(task, failure)` awaits the owned task. It passes a failure
to the supplied observer or propagates it when no observer is present.
Call it as a background statement for independent handlers and writes.
Their results and failures belong to the program loop even after close.
There is no per-source list of deliveries. Immediate invocation errors
still reach the caller of the handler.

A source's own accept, receive, signal or exit watcher must not keep
the program running. `watchSource(task)` retains one such task through
an idle registration on this loop. No registration polls for progress.
Give the task a weak reference to its completion record and a token.
On completion record any uncaught error and request one turn. That
turn ends the registration and propagates the error once. This also
preserves the original failure if the uncaught hook itself fails.
Closing a source first wakes its pending read. Releasing a request
can cancel its pending registration. Cancellation releases the task
after the current callback returns. A listener can close its own
source without dropping the executing frame.

`src/events/transport.mojo` uses the [shared Delivery handler](https://github.com/tsoniclang/globals-mojo/blob/main/docs/web/timers.md#scheduling)
from `src/timers/handles.mojo`. The private token has loop-local identity
by slot and turn. `src/events/transport.rules.json` limits creation,
refresh and cancellation to the program thread. These operations cannot
fail under the loop contract. Registration takes one owned zero-argument
callback and invokes it only on a later turn. Refresh and cancellation
only change the registration and schedule work. Neither reenters user
code. The loop ends the callback once after a pending call returns.

## Private endpoint events

An endpoint on this loop can reserve a negative key below the program
event keys. Reuse the status callback, live ticket checks and deferred
release of active listeners. Dispatch to this key only. When the source
closes, detach every remaining ticket for that key, even if a listener
throws. No private key addresses a signal or a standard stream.

## Process events

`src/events/registry.mojo` owns one listener registry per loop. Its
Tsonic declarations and rules are in the same folder. The first
use of the registry on the program loop installs the runtime ending and
uncaught hooks. A loop-local handle shares the registry and releases
the loan of native state before any invocation. Each registration
holds one `Called`. The synchronous Status callback takes an exit code
or signal number. The synchronous Notice callback takes a message,
name, code and detail. The last two are optional loans valid only for
the current invocation. A snapshot holds
the slots present at the start of dispatch. A closed slot receives no
further call even in that snapshot. On removal mark it closed now,
then end it exactly once after its final active call. Detach before
calling end. At shutdown end all remaining callbacks, including after
errors. Signal setup and ticket removal can fail. Reading an existing slot
and taking a snapshot are total on the owning loop. The six listener
constructors retain the owned callback and allocate the entry only.
Preparing a signal, awaiting descriptor readiness and reading the mask
can fail. Dispatch, removal and reporting a stream event can reenter the
program, and propagate failures of listeners or their cleanup. The
ticket belongs to the registration, whose close operation owns a copy.
A registered callback cannot borrow a caller's temporary.

Process input and output observations use the same slots as process
events. Read and write failures also reach the operation that observed
them. A synchronous error listener which throws has no further receiver.
It goes to the loop's uncaught hook. Preserve the original operation
outcome when the hook takes that failure.

Use [the two runtime hooks](https://github.com/tsoniclang/tsonic-mojo/blob/main/docs/design/lld/05-tasks-and-threads.md)
on the first loop. Before normal termination deliver pending warnings
then beforeExit. Exit receives the current code, defaulting to 1 on failure
and 0 otherwise. A failing beforeExit or exit listener does not prevent later listeners in that phase.
An unhandled task invokes rejection listeners when present, otherwise
uncaught listeners. All other uncaught errors invoke only uncaught
listeners. The hook reports whether anyone received the error. An
error from the listener itself fails the program. A missing listener
for an error without another receiver goes through this same runtime
path. Keep the response of an HTTP request handler and ordinary
failures observed by a caller with their existing receiver.

`src/system/signals.mojo` supplies the signal names and their native
numbers to the `node:os` table. Retain distinct names for aliases, in
the order used for reverse lookup. `src/events/signals.mojo` selects
the host source at compile time. Its `Signals` trait exposes the descriptor,
subscription queries and the install, restore and take operations.

On Linux, `src/events/linux.mojo` owns one nonblocking close-on-exec eventfd.
Only the program loop starts and consumes it. Linux x86-64 uses the
glibc sigaction fields and offsets. Mojo 1.3 has no mutable module
variables. One private assembly expression in this module supplies
the address of the 16-byte, eight-byte aligned `tsonic_node_signal`.
Its two atomic words hold the descriptor and pending signal mask.
Publish the descriptor before installing the first handler and keep
it until process exit because a handler
on another thread may still be writing after disposition restoration.
An arm64 port needs its own address instruction and checked ABI layout. The first subscription
saves the old disposition and installs the handler with SA_RESTART.
The handler saves errno, sets the bit at signal number minus one,
writes one to the eventfd and restores errno. A full counter already
has a wake pending. The loop reads the counter before exchanging the
mask with zero so a concurrent arrival cannot go missing. It delivers
one notification per set bit, in increasing signal number. On final
detach restore the saved disposition,
retaining the program's protection against SIGPIPE. Never run the
callbacks in a signal context. Report installation and reading errors
with their saved system code. A child receives default dispositions
before executing its program.

On macOS, `src/events/macos.mojo` registers EVFILT_SIGNAL filters
on a private kqueue. Save the original disposition and install a
returning handler with SA_RESTART so a subscribed signal cannot take
its default action. A ready queue wakes the main loop. A nonblocking
read collects the current signal numbers into one mask, then delivery
takes the lowest set bit each time. A repeat in a batch is one
notification. Removing a listener clears its bit, removes the filter
on final detach and restores the disposition. Final shutdown restores
all remaining dispositions. The native handler never invokes the program.

Warnings are removed for delivery in order. If a listener fails, offer
its failure to the uncaught listener and continue with the next warning
when handled. Keep later warnings ahead of those queued by the current
listener. In transport delivery, lend the whole error to `uncaught`.
The native call retains no loan and forwards the original location and
prior handler decision. It can call user code and propagate its failure.

A watch closes its listener lists as a unit. Remove the current entries
under the list lock, then mark them detached and release them outside
the lock. A listener already running holds its own snapshot reference
until it returns. A failing source without a listener forwards the
original failure through the same `uncaught` operation.

The same program registry owns the saved terminal settings. Its terminal
operations use Linux termios, with no callback or suspension while a
setting is borrowed. Inspecting the saved mode cannot fail. A change
can fail in either system call. Restore the saved block when leaving
raw mode and on termination. `endProgram` also restores before direct
exit because a second exit from inside an exit listener skips all
remaining notifications and cleanup. A final restoration attempt can
run without a live Tsonic scope.

## Checks

The installed process event case checks an uncaught failure handled
once, a handled warning-listener failure, warnings before beforeExit, code changes by a listener, and
addition and removal during delivery. The native process check raises
two different signals before consuming either, repeats one and checks
the coalesced order, errno preservation and disposition restoration.

Check dispatch order, recursive emit, once removal, listener errors,
release on detach before dispatch, self-removal, successful and failed
completion, and release after a source's last event. Test coalesced
and early wakes, simultaneous rejection of a second waiter and immediate
reuse after cancellation. In `test/platform/emitter-release.ts` release
a pending one-shot wait and check the exact listener count before and
after. Under address checking drop the server while a handler is active.
The handler finishes the exchange and its capture is released once.
Exercise two errors after explicit close in the common client. The JavaScript transport has the same
callback ownership at its own platform edge.

### Files of events

- `src/events/__init__.mojo`
- `src/events/registry.mojo`
- `src/events/registry.rules.json`
- `src/events/registry.ts`
- `src/events/signals.mojo`
- `src/events/linux.mojo`
- `src/events/macos.mojo`
- `src/events/transport.mojo`
- `src/events/transport.rules.json`
- `src/events/transport.ts`
- `src/events/wake.mojo`
- `src/events/wake.rules.json`
- `src/events/wake.ts`
- `src/events/warning.mojo`
- `src/events/warning.rules.json`
- `src/events/warning.ts`
- `src/events.ts`
