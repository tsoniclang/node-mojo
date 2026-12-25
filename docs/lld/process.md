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

## Writes to a closed peer

A closed pipe reports `EPIPE` through the operation's error channel. A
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
