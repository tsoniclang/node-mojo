# node:process

| Export | Where | Way |
| --- | --- | --- |
| `WriteStream.write` | `process.mojo` | `write(2)` to the descriptor 1 or 2 until all bytes are out. `EINTR` is repeated; `EAGAIN` waits with `poll`. No buffer in the program, so nothing is lost at `exit`. |
| `argv` | `process.mojo` | `std.sys.argv()`, with the program twice at the front |
| `cwd` | `process.mojo` | `getcwd` with a block that the C library makes; it is freed after the copy |
| `env` | `process.mojo` | `getenv`; a missing variable is `null`, an empty one is an empty text |
| `exit` | `process.ts`, `process.mojo` | only on the first thread (`gettid() == getpid()`), else `ERR_WORKER_UNSUPPORTED_OPERATION`. Then `exit` of the C library. |
| `pid` | `process.mojo` | `getpid` |
| `platform` | `process.ts` | `"linux"` |
| `stdout`, `stderr` | `process.ts` | a new `WriteStream`, which only says which of the two it is |

## Host operations

`process/values.ts` supplies the copied snapshot types and validation.
`process.ts` groups the public overloads over `process.mojo` with the
effects in `process.rules.json`. Read the live environment on each access.
The environment handle has no snapshot except the owned list of names.
Reject NUL before calling libc and preserve absence separately from an
empty variable. `chdir` changes the process directory. Program arguments
have the executable in both leading positions on a native host.

Use the Linux monotonic clock for `hrtime`, the process start time for
uptime, `getrusage` for process and thread time, and process and cgroup
records for memory use. Preserve the reference units and bounds. Subtract
a supplied previous CPU snapshot without changing it. Derive process
identity, credentials, executable, release, signal and mask operations
from the host. Keep results independent of subsequent calls. The exit
code belongs to the program and a null value clears it.

The text sink borrows the process descriptor. The shared byte streams,
listeners, resize and subscription behavior depend on the stream and
event groups. No separate adapter implements those groups here.

## Native rules

`programArguments` copies immutable startup arguments. `onFirstThread`,
`processNumber` and the direct numeric id queries use total Linux calls.
A valid clock id and local timespec make the monotonic clock query total.
These operations can run on any thread. A current-directory query can
also run on any thread using a call-local result and a thread-local error.
It raises on a system failure. The descriptor writer has thread-local
signal protection and no shared buffer. It may fail on an output error.
No call retains a slice, an environment pointer or a client callback.

Access to mutable process settings and environment storage belongs to
the program thread. Mutations, process record reads and account lookups
propagate errors. Exit and abort check the first thread before calling
the terminal operation, which never returns and has no failure result.
Getter operations on a `Defaultable` program state read initialized values
and cannot fail.

## Writes to a closed peer

`pipe.mojo` comes from globals-mojo and owns the guard for process and
file writes. Regular files cannot raise SIGPIPE and bypass the guard. A closed pipe reports `EPIPE` through the operation's error channel. A
socket send uses `MSG_NOSIGNAL`. For a pipe or redirected standard output,
the writing thread blocks `SIGPIPE` with `pthread_sigmask` and saves its
previous mask. It checks whether a signal is already pending, performs the
write and saves errno immediately. On EPIPE with no prior pending signal
it consumes only the newly generated signal with a zero-timeout
`sigtimedwait`, retrying an interruption. No pending signal is also valid
when the caller ignores SIGPIPE. Every exit restores the saved mask. The
operation preserves a previously pending signal and the process-wide
disposition. A failure to establish protection prevents the write.
Tests cover a closed reader, an initially blocked signal and a pending one.
