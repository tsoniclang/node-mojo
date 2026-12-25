# node:console

The [node-js console form](https://github.com/tsoniclang/node-js/blob/main/docs/host/console.md)
requires `node:stream` for both the default and custom writers. The shared
stream group supplies that owner before this module is installed. A
pending console client names `node:stream` as its missing dependency.

Copy the portable Tsonic console logic and formatting from node-js.
Each Console owns counters, timers and indentation. Module calls use a
single lazily initialized `Defaultable` store on the program thread.
Reading and updating those numbers has no external error channel.
Format all loaned text before the task waits, then deliver through the
selected writer. Writer errors reach the task unless the console's
ignoreErrors option absorbs them. Leave supplied streams open. No
native function retains a loan or invokes a callback.

## Files and proof

Pin `src/console.ts`, `src/console/format.ts` and `src/console/state.ts`.
The state declarations have their implementation and rules in
`src/console/state.mojo` and `src/console/state.rules.json`.
`src/console/__init__.mojo` is the native package boundary.
The default writer and user-supplied sinks share formatting and differ
only in delivery. Verify separate stderr, delayed completion, counters,
group indentation, monotonic timings and a failing supplied sink.
