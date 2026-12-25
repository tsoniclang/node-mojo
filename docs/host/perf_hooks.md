# node:perf_hooks

The [common perf_hooks contract](https://github.com/tsoniclang/node-js/blob/main/docs/host/perf_hooks.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/perf_hooks` of node-js.

## Timeline

`src/perf_hooks.ts` owns mark lookup, measure overloads, observers
and ordering. `src/perf_hooks/entries.ts` holds value records.
Use `src/perf_hooks/__init__.mojo` and `src/perf_hooks.rules.json` for
the clock and start time, `src/perf_hooks/entries.mojo` and adjacent
rules for the private timeline. The loop's Defaultable state owns
entry storage. A read returns a snapshot. Sort by start time with
stable equal entries, and clear matching records only.

Read CLOCK_MONOTONIC for elapsed time. Subtract in integer nanoseconds
before converting the elapsed measurement to fractional milliseconds.
Read CLOCK_REALTIME only to correlate the origin. Resolve duplicate
mark names to the last one. A reversed pair gives a negative derived
duration. Explicit negative duration, all three endpoints and missing
marks fail. Queue each observer once per delivery turn. Disconnect
drops registrations without interrupting a running delivery.

## Native rules and proof

Clock reads on these Linux clocks are total and thread-local. Timeline
mutation and observation belong to the program loop. Direct record
queries cannot fail. Validation and observer errors belong to the
Tsonic operation. Test duplicate and cleared marks, reverse ordering,
negative derived starts, invalid options, delivery and disconnect.
