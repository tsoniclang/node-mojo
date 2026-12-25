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

`once` resolves once and detaches its error registration as well.
`on` owns its queue and detaches on return, failure and early close.
No native event queue duplicates the payload store. The warning on a
listener count over the configured limit uses `src/events/warning.ts`
and its native writer through descriptor 2. The writer reports write
errors. Its work runs on the program thread with the registration.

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

`src/events/transport.ts` owns asynchronous listener failure delivery.
Observe the task on the originating thread. Release the failure callback
both after invoking it and after successful task completion. End it when
registration fails. Preserve the original error as the source's event.
A native callback cannot hold a task or an application argument.
A reconnectable socket or server keeps its registrations through close.
The final wrapper release ends them. Keep error listeners until every
active handler task settles, even after source release. Explicit removal
always prevents later calls.

## Checks

Check dispatch order, recursive emit, once removal, listener errors,
release on detach before dispatch, self-removal, successful and failed
completion, and release after a source's last event. Test coalesced
and early wakes, simultaneous rejection of a second waiter and immediate
reuse after cancellation. The JavaScript transport has the same
callback ownership at its own platform edge.
