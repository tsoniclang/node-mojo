# node:timers

The [common timers contract](https://github.com/tsoniclang/node-js/blob/main/docs/io/timers.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/timers` of node-js.

## Callback timers

Pin `src/timers.ts`, `src/timers/tokens.ts` and `src/timers/promises.ts`.
`src/timers/__init__.mojo` supplies the callback operations, with
`src/timers.rules.json`. Take `src/timers/handles.mojo` from globals-mojo.
It owns the active registration, callback, flag and loop token.
`src/timers/tokens.mojo` binds each private native callback handle to
one `NativeTimer`. `src/timers/tokens.rules.json` states their facts.
Handle identity is the identity of the underlying registration.
Only the program loop can mutate these records.

A callback timer has one active loop registration. Its Handler owns
the callback through a trait derived from `tsonic_runtime.callback.Callback`.
Invoke with the loop as the only input, outside any loan of the timer
record. Mark a one-shot handle closed before entering the callback.
Refresh resets a live timeout relative to the current time without
copying its callback. Closing detaches the registration immediately.
An interval handler returns its next delay. The loop uses it only if the
registration is still live and no refresh has supplied a new deadline.
Run the handler's end exactly once after a failed or final call, or on
cancellation. A self-cancel ends only after return. Forward a failure
of invocation or end through the loop's Failure path.

Convert uint32 milliseconds directly to uint64 nanoseconds, including
zero and values above 2147483647. Never clamp or warn about a valid delay. Immediate
callbacks wait for the next turn. Ref and unref set the reported flag.
After main only background tasks keep the program running. A timer alone does not.

## Promise timers

`src/timers/wait.ts` declares the private operations of `src/timers/wait.mojo`.
Their effects are in `src/timers/wait.rules.json`. A one-shot wait returns
the result of `loop.sleep`, including delay zero for an immediate. Closing
this Pending removes its timer. The reference flag has no effect
on a one-shot wait. JavaScript needs a separate promise abort guard.
For repeated ticks one Handler owns an interval registration, with a
shared count of ready ticks and at most one waiting Signal. Consume
a ready tick immediately, or take the pending value of the Signal.
Interval identity follows the shared state. The Tsonic generator
yields the tick count and clears the registration in finally.
schedulerWait uses the one-shot wait. Closing an interval cancels the
loop token, including when the handler has been detached.

## Native rules and checks

Dropping a pending one-shot task on Mojo cancels the wait. Exercise
that release in `test/platform/timer-release.ts`. The client checks that
shutdown does not wait for the long timeout. The shared ticks
client consumes or explicitly closes each operation.

Creation and cancellation of an in-memory loop record, boolean flag
updates and closed checks are total. Callback errors follow
the program's error path. A task operation fails at await. Never hold
a loan across invocation, registration or wake. Verify normal completion,
cancel before the first call, cancellation inside a callback, a throwing
callback, timer refresh, large delays, interval and iterator close
and release at the last turn of the loop.

### Files of timers

- `src/timers/__init__.mojo`
- `src/timers/handles.mojo`
- `src/timers/promises.ts`
- `src/timers/tokens.mojo`
- `src/timers/tokens.rules.json`
- `src/timers/tokens.ts`
- `src/timers/wait.mojo`
- `src/timers/wait.rules.json`
- `src/timers/wait.ts`
- `src/timers.rules.json`
- `src/timers.ts`
