# node:child_process

The [common child_process contract](https://github.com/tsoniclang/node-js/blob/main/docs/host/child_process.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/child_process` of node-js.

## Launch

`src/child_process.ts` owns overloads and results. `options.ts` validates
the signal and stream choices. Pin both files, `src/child_process/native.ts` for
the option and result records and `src/process/environment.ts`
for the environment snapshot. `src/child_process/bindings.ts` supplies
launch and execution to the common overloads. `platform.ts` owns the
ChildProcess facade and event delivery. `system.ts`, `system.mojo` and
the adjacent rules provide the native boundary. `launch.mojo` owns
descriptor setup and launch. `pump.mojo` owns the synchronous transfer
loop and shared capture. The package root is empty. Use posix_spawn with file actions for the
child's working directory and standard descriptors. A shell command
uses the configured shell. execFile and spawn pass arguments as an
array unless the caller explicitly requests shell interpretation.
Validate NUL, environment keys and mode choices before opening pipes.
Resolve the executable using the selected environment's PATH.
Skip a PATH entry that is a regular file. Return ENOTDIR when the
working directory itself is a file, even for a missing executable.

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

On Linux keep the pidfd from creation through final status and use
waitid once the descriptor is readable. On macOS use waitpid after
the private kqueue signals exit or reports that the child already exited.
Collect the status exactly once, independently of the input and output
streams. A signal or timeout uses the stable child identity. A
completed launch delivers exit before close. Both touched output streams
finish or close before the close event. An explicit kill and a timer ending on
the same turn cannot terminate a later process using the same number.

Handles, delivery and timers are local to the registering loop. Status
inspection of stored fields cannot fail. Launch and descriptor operations
can fail with a system code. Task forms validate inside the task and
own their inputs. A detached or final listener releases exactly once.
The program loop owns one status monitor per spawn and registers it
before returning. Its first turn delivers spawn or start failure.
Dropping a process handle releases its pipe references. Other stream owners
can still read. The monitor keeps the native status descriptor until reaping. It holds only a weak reference to
the wrapper's outputs while waiting. A pending wait observes a stored
exit when an uncaught-error listener handles a callback failure. Repeated or concurrent waiters never
reap a second time. No ref flag is observable on this target.

A worker uses the same plan and one extra inherited Unix socket.
Use a dup2 action on Linux or an explicit inheritance action on macOS.
The worker supplies the two identity entries while building its private
environment. Ordinary child launches never inherit a worker channel.

When the child exits, close untouched output pipes without reading.
The native stream records EOF for a later first read. Touched outputs
continue until their own EOF or close. Notify close after both outputs
are done. The process does not own any bytes buffered for a public
pipe. A full pipe blocks the child. A timeout or signal can still
interrupt that process.

### Native launch and exit

`launch.mojo` selects `linux.mojo` or `macos.mojo` at compile time.
The host determines file action, attribute and signal mask sizes. Use
a whole aligned word for the four-byte Darwin mask. The `Spawn` trait
supplies pipe creation, inherited descriptor actions, signal mask and flags, and the
operations to monitor, signal and reap one child.

Use posix_spawn_file_actions_addchdir_np, POSIX_SPAWN_SETSID for
detached launches, pipe2, F_DUPFD_CLOEXEC, pidfd_open,
pidfd_send_signal and waitid(P_PIDFD) on Linux x86-64. Child signal
masks start empty. Reset ignored signals in the child. The parent's
signal settings are unchanged. A pidfd-open failure ends and reaps
that unreported child. Before launch or while no signal can be sent,
release all private descriptors on failure.

On macOS arm64 the action and attribute objects each hold one opaque
pointer. Set POSIX_SPAWN_CLOEXEC_DEFAULT and identify each inherited
standard descriptor or worker channel with an explicit file action.
Pipe ends have FD_CLOEXEC. Move new descriptors above 2 and make only
the parent end nonblocking. Set POSIX_SPAWN_SETSID for a detached child.

Register EVFILT_PROC and NOTE_EXIT on a private kqueue for this PID.
If registration returns ESRCH, the child has exited already. Call waitpid
immediately and save the result. The asynchronous wait then completes
without registering a descriptor. Otherwise the loop or the synchronous
pump waits for the queue to become readable before waitpid. Record a
normal exit or the negative signal number and close the queue. Retry
waitpid after EINTR. Send a signal with kill only while the child remains
unreaped. If the status monitor cannot be installed, terminate and reap
the child before reporting the setup error.

A plan owns strings and exposes no raw address. Build argv and envp
only after all strings are final. A failed validation, launch, signal,
wait, pipe operation or conversion with a system code may fail on the
program thread. The private handle constructors, local setters,
identity and reads of stored fields cannot fail. Removing a pipe
from its slot transfers it once. Only the registering thread accesses
these fields. All native operations return before callbacks run.
The monitor defers delivery with an immediate. Await
each output concurrently for execFile. The synchronous form uses
poll, the same byte limit per output and the same saved exit result.
On timeout or output overflow, signal the direct child and close the
buffered call's own pipe ends. Interrupt pending readers before closing
their descriptors. Retain the output already collected and wait only
for the direct child. A descendant holding a pipe cannot prolong the
call past termination of that child. Streams transferred to a spawn
caller remain under the caller's control.

## Tests

Check missing commands, explicit shell, argument boundaries, overrides
of cwd and environment, byte and text results, both output limits, early
close, timeout and termination, child exit before pipe end, a large
simultaneous input and output and a throw in a listener.

Check closure of an untouched output, EOF on a late read, error and
status replay, a blocked writer interrupted with a timeout, descriptor
counts and process ownership. Test fixtures alone can request the
Node runner through `TSONIC_TEST_NODE`. The native code has no Node
dependency.

### Files of child_process

- `src/child_process.ts`
- `src/child_process/__init__.mojo`
- `src/child_process/bindings.ts`
- `src/child_process/launch.mojo`
- `src/child_process/linux.mojo`
- `src/child_process/macos.mojo`
- `src/child_process/native.ts`
- `src/child_process/options.ts`
- `src/child_process/platform.ts`
- `src/child_process/pump.mojo`
- `src/child_process/system.mojo`
- `src/child_process/system.rules.json`
- `src/child_process/system.ts`
