# node:timers

The [common timers contract](https://github.com/tsoniclang/node-js/blob/main/docs/io/timers.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/timers` of node-js.

## Callback timers

Pin `src/timers.ts`, `src/timers/handles.ts` and `src/timers/promises.ts`.
`src/timers/__init__.mojo` supplies the callback operations, with
`src/timers.rules.json`. `src/timers/handles.mojo` owns the shared
timeout, immediate, cancel and interval records. Give the native
handle classes their facts in `src/timers/handles.rules.json`.
Only the program loop can mutate these records.

A callback timer has one active loop registration. Its Handler owns
the callback through a trait derived from `tsonic_runtime.callback.Callback`.
Invoke with the loop as the only input, outside any loan of the timer
record. Mark a one-shot handle closed before entering the callback.
Refresh resets a live timeout relative to the current time without
copying its callback. Closing detaches the registration immediately.
An interval supplies the next delay only if still open after invocation.
Run the handler's end exactly once after a failed or final call, or on
cancellation. A self-cancel ends only after return. Forward a failure
of invocation or end through the loop's Failure path.

Convert uint32 milliseconds directly to uint64 nanoseconds, including
zero and values above 2147483647. Never clamp or warn about a valid delay. Immediate
callbacks wait for the next turn. Ref and unref set the reported flag.
The end of main stays the end of the program.

## Promise timers

`src/timers/promises.mojo` and `src/timers/promises.rules.json` return
a Pending for each requested wait. An owned guard cancels the registered
timer when the wait ends early. Wake through the loop. Repeated ticks
are counted until the next request, with only one outstanding consumer.
The Tsonic generator emits the count and clears the registration in
finally. schedulerWait uses this same path.

## Native rules and checks

Creation and cancellation of an in-memory loop record, boolean flag
updates and closed checks are total. Callback errors follow
the program's error path. A task operation fails at await. Never hold
a loan across invocation, registration or wake. Verify normal completion,
cancel before the first call, cancellation inside a callback, a throwing
callback, timer refresh, large delays, interval and iterator close
and release at the last turn of the loop.
