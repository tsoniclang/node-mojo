# node:process

| Export | Where | Way |
| --- | --- | --- |
| `WriteStream.write` | `process/__init__.mojo` | The shared write operation to descriptor 1 or 2 until all bytes are out. `EINTR` is repeated; `EAGAIN` waits with `poll`. No buffer in the program, so nothing is lost at `exit`. |
| `argv` | `process/__init__.mojo` | `std.sys.argv()`, with the program twice at the front |
| `cwd` | `system/context.mojo` | `getcwd` with a block that the C library makes; it is freed after the copy |
| `env` | `system/context.mojo` | `getenv`; a missing variable is `null`, an empty one is an empty text |
| `exit` | `process.ts`, `process/__init__.mojo` | only on the first thread (`gettid() == getpid()`), else `ERR_WORKER_UNSUPPORTED_OPERATION`. Then `exit` of the C library. |
| `pid` | `process/__init__.mojo` | `getpid` |
| `platform` | `process.ts` | `"linux"` |
| `stdout`, `stderr` | `process.ts` | a new `WriteStream`, which only says which of the two it is |

## Host operations

`process/values.ts` supplies the copied snapshot types and validation.
`process.ts` groups the public overloads over `process/__init__.mojo` with the
effects in `process.rules.json`. Read the live environment on each access.
The private `system/context.ts` declares `workingFolder` and `variable`
with effects in `system/context.rules.json`. This gives path and OS
queries access to these two independent operations without importing
process streams or creating a cycle through the OS signal table.
The environment handle has no snapshot except the owned list of names.
Reject NUL before calling libc and preserve absence separately from an
empty variable. `chdir` changes the process directory. Program arguments
have the executable in both leading positions on a native host.

Use the Linux monotonic clock for `hrtime`, the process start time for
uptime, `getrusage` for process and thread time, and process and cgroup
records for memory use. Preserve units and native integer bounds. Subtract
a supplied previous CPU snapshot without changing it. Derive process
identity, credentials, executable, release, signal and mask operations
from the host. Keep results independent of subsequent calls. The exit
code belongs to the program and a null value clears it.

`version` names the supported Node interface. One version constant
supplies `v26.13.1` and `versions().get("node")` without its `v`.
The full suite requires the same Node version. `release` returns `node`.
No Node runtime runs in this program. Report versions of other components
only when they are actually loaded. A native executable has no separate
interpreter flags.

The main thread's `Loop.status` holds the optional signed exit code.
`programStatus` and `setProgramStatus` have the loop as their only
implicit input. They read and write the field directly, with no system
call or failure. Only the program thread uses it. The target owns the
exit from a normal main and the handling of an uncaught failure. The
installed clients verify the status on normal return, after an await,
after a clear and after a throw, along with full pipe output.

The text sink borrows the process descriptor. The shared byte streams,
listeners, resize and subscription behavior depend on the stream and
event groups. No separate adapter implements those groups here.

## Stateless queries

`process.ts` declares the following functions of `process/__init__.mojo`. A
snapshot is taken once per call, with public conversion in Tsonic.

| Declaration | System source and errors |
| --- | --- |
| `parentNumber(): int32` | getppid, total |
| `userNumber(effective: boolean): uint32`, `groupNumber(effective: boolean): uint32` | getuid or geteuid and getgid or getegid, total |
| `groupNumbers(): uint32[]` | getgroups, include the effective group if absent. Preserve the system error on failure. |
| `monotonicTime(): int64` | clock_gettime with CLOCK_MONOTONIC, nanoseconds, total on Linux |
| `processAge(): float64` | CLOCK_BOOTTIME minus /proc/self/stat start ticks divided by sysconf(_SC_CLK_TCK), seconds |
| `cpuNumbers(thread: boolean): int64[2]` | getrusage for the calling thread or process, user and system microseconds |
| `resourceNumbers(): int64[16]` | getrusage for the process in ResourceUsage constructor order |
| `memoryNumbers(): int64[5]` | resident bytes from /proc/self/statm, allocator bytes from mallinfo2. A native heap has no separately accounted V8 external storage or ArrayBuffers. |
| `memoryLimit(): int64`, `availableBytes(): int64` | Read effective memory constraint and usage from cgroup files and the free bytes of node:os. Resolve the mount root from /proc/self/mountinfo. Apply finite cgroup v1 or v2 limits along the visible ancestor chain and account for usage at each level. No limit gives zero for the constraint. Cap available bytes at physical free memory. |

All process records and system query results use local storage. They may
run on any thread. Except for the total operations above, propagate
system errors by code, invalid host records as EIO and unrepresentable
values as ERR_OUT_OF_RANGE. Release all temporary storage on every exit.

## System records and changes

Use `system/descriptor.mojo` to read the system records.
`process/cgroup.mojo` locates the memory controller of the calling process.
Match its group with the root field of a visible mount and read each
level up to that mount. Respect finite `memory.max` and `memory.high`
on v2 and hard and soft limits on v1. A level with no controller adds
no constraint. A system error other than an absent file propagates.
Deduct usage at the level whose limit it belongs to. The constraint
query alone needs no usage reads.

`process/account.mojo` resolves user and group names through reentrant libc
lookups with call-local scratch storage. Missing names and user ids give
`ERR_UNKNOWN_CREDENTIAL`. Resolve every name before changing groups.
Run process credential and mask changes only on the program thread.
Read the mask from `/proc/self/status` so a query never changes it.
Read signal names and numbers from the same host table as `node:os`.
Unknown names report `ERR_UNKNOWN_SIGNAL`. Match exact case in kill
and listener registration. Only child operations accept case variants.
Linux lacks `SIGBREAK`.
The Linux program query tests compare ids and groups with Node. They check
the process directory, a live environment, titles, memory limits, mask
round trips, invalid signal names and account lookup failure.

The executable path resolves `/proc/self/exe`. The title begins with
the first program argument. A title update sets the Linux thread name
and retains the full title on the program thread because the kernel name
holds at most 15 bytes. A lookup of the environment copies only the
requested text. Names come from the live `environ` array. As on Node,
an empty name and one containing `=` cannot store a variable. Reject
embedded NUL first. Without a listener emit a warning on descriptor 2
with its type, code, message and optional detail. Subscriptions belong
to the event group.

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
The abort operation calls libc abort to deliver SIGABRT. Mojo's trap
can deliver SIGILL. Check the signal from an installed child process
with core dumps disabled.
Getter operations on a `Defaultable` program state read initialized values
and cannot fail.

## Writes to a closed peer

`system/write.mojo` comes from globals-mojo. Its
[output design and measurements](https://github.com/tsoniclang/globals-mojo/blob/main/docs/web/console.md#output)
govern process and file writes. Both regular files and pipes use one
`pwritev2` with offset −1 and `RWF_NOSIGNAL` (0x100) per attempt. Use
`MSG_NOSIGNAL` on a socket. The helper retries interruptions and completes
short writes. A failed operation reports its errno, including EPIPE.

EOPNOTSUPP writes nothing. Use a SIGPIPE guard for that write only, with
no capability cache or descriptor classification. Preserve the calling
thread's prior mask and any pending SIGPIPE. Consume only a newly generated
signal after EPIPE. Leave the process disposition alone. Test both paths
with a closed reader, including a previously blocked and a previously
pending signal for the fallback. The mask costs more than an unguarded
write in a 23-byte Linux control, adding 1,286 ns on a pipe and 992 ns
on a regular file. The direct operation avoids that cost.

## Delivery

`src/process/streams.ts` adapts the private process endpoints to the
byte stream contracts. `src/process/events.ts` owns subscriptions.
`src/process/native.ts`, `src/process/native.mojo` and
`src/process/native.rules.json` supply readiness and signal operations.
The event loop owns timers, readiness and detachment. The process
owner delivers listeners on the program loop, including beforeExit
and exit in the runtime endprogram hook. No callback outlives its
source. Mutable state is program-thread only. A local closed flag
cannot fail. Terminal queries, registration and waits report coded
system failures. Do not change a process-global signal disposition
as a side effect of closing a stream.

Credential access belongs to `src/process/account.mojo` and cgroup
measurement belongs to `src/process/cgroup.mojo`. The native module lives in
`src/process/__init__.mojo`. Process primitives that workers must
never call check the thread and native worker identity first.

### Files of process

- `src/process/__init__.mojo`
- `src/process/account.mojo`
- `src/process/cgroup.mojo`
- `src/process/values.ts`
- `src/process.rules.json`
- `src/process.ts`
