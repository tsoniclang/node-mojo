# node:child_process

The [common child_process contract](https://github.com/tsoniclang/node-js/blob/main/docs/host/child_process.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/child_process` of node-js.

## Launch

`src/child_process.ts` owns option validation, overloads and results.
Pin `src/child_process/options.ts` and `src/process/environment.ts`.
`src/child_process/native.ts` describes the launch inputs and
one owned child. `src/child_process/native.mojo` and adjacent rules
provide the Linux boundary. `src/child_process/__init__.mojo` owns
descriptor setup and launch. Use posix_spawn with file actions for the
child's working directory and standard descriptors. A shell command
uses the configured shell. execFile and spawn pass arguments as an
array unless the caller explicitly requests shell interpretation.
Validate NUL, environment keys and mode choices before opening pipes.
Resolve the executable using the selected environment's PATH.

Create only requested pipes, close-on-exec, and close parent and child
ends on every failed launch. Set nonblocking on the parent ends only.
Do not alter process-global signal handling. Close stdin once its input
is exhausted. Consume stdout and stderr independently even when the
input pipe blocks. Decode after collecting the selected bytes. Preserve
a separate byte count for each output limit. Never conflate a nonzero
exit with a spawn error. Reject excess output with the specified error
and still reap the child. A synchronous operation must service all
three pipes while blocked to avoid a full-pipe deadlock.

## Lifetime

Hold a Linux pidfd from creation through final status. The loop
waits for readable pidfd and obtains the status with waitid exactly
once. Keep the final status independent of the input and output
streams. A signal or timeout uses the stable child identity. A
successful exit notifies exit listeners before close, which follows
the end of borrowed streams. An explicit kill and a timer ending on
the same turn cannot terminate a later process using the same number.

Handles, delivery and timers are local to the registering loop. Status
inspection of stored fields cannot fail. Launch and descriptor operations
can fail with a system code. Task forms validate inside the task and
own their inputs. A detached or final listener releases exactly once.

## Tests

Check missing commands, explicit shell, argument boundaries, overrides
of cwd and environment, byte and text results, both output limits, early
close, timeout and termination, child exit before pipe end, a large
simultaneous input and output and a throw in a listener.
