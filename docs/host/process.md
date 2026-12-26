# node:process

| Export | Where | Way |
| --- | --- | --- |
| `WriteStream.write(text)` | `process/native.mojo` | Write to descriptor 1 or 2 until all bytes are out. Retry `EINTR` and wait with `poll` on `EAGAIN`. No program buffer remains at `exit`. |
| `argv` | `process/__init__.mojo` | `std.sys.argv()`, with the program twice at the front |
| `cwd` | `system/context.mojo` | Copy the block from `getcwd` and free it. |
| `env` | `system/context.mojo` | `getenv` returns `null` for an absent variable and empty text for an empty one. |
| `exit` | `process.ts`, `events/registry.mojo` | Require the program's first thread and reject a worker with `ERR_WORKER_UNSUPPORTED_OPERATION`. Restore terminal settings and call the loop's immediate exit operation. |
| `pid` | `process/__init__.mojo` | `getpid` |
| `platform` | `process.ts` | `"linux"` or `"darwin"` |
| `stdout`, `stderr` | `process.ts` | a new `WriteStream` sharing its byte and completion state with its writable view |

## Host operations

`process/values.ts` supplies the copied snapshot types and validation.
`process/environment.ts` takes the validated map snapshot shared with
node-js. Both environment enumeration and child launch borrow the
live environment through `system/context.mojo`. Read the address of
`environ` on Linux and call `_NSGetEnviron` on Darwin. Neither caller
retains the pointer.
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

On Linux use the monotonic clock for `hrtime`, the process start time for
uptime, `getrusage` for process and thread time, and process and cgroup
records for memory use. Preserve units and native integer bounds. Subtract
a supplied previous CPU snapshot without changing it. Derive process
identity, credentials, executable, signal and mask operations
from the host. Keep results independent of subsequent calls. The exit
code belongs to the program and a null value clears it.

`version` names the supported Node interface. One version constant
supplies `v26.13.1` and `versions().get("node")` without its `v`.
The full suite requires the same Node version. `release` returns `node`.
The executable does not use a Node runtime. The version map reports
the interface version. A native executable has no separate
interpreter flags.

The main thread's `Loop.status` holds the optional signed exit code.
`programStatus` and `setProgramStatus` have the loop as their only
implicit input. They read and write the field directly, with no system
call or failure. Only the program thread uses it. The target owns the
exit from a normal main and the handling of an uncaught failure. The
installed clients verify the status on normal return, after an await,
after a clear and after a throw, along with full pipe output.

## Standard streams

The pin of `src/process/streams.ts` supplies the ReadStream, WriteStream
and WindowSize classes. `src/process/native.ts`, its rules and its Mojo
companion supply the platform operations. The private ReadStreamHandle
holds one UTF-8 decoder from string_decoder and opens a borrowed view of input.
Handle copies share decoder state across waits. Decode incomplete
suffixes only on the next chunk or at EOF. The first access inspects
the descriptor and may report a host failure. Adopt it without ownership.
All views close independently of the descriptor. File input uses the
pool and pipe input uses the single loop readiness wait.
Byte output uses the common sink. Synchronous text writes use the
same descriptor writer without allocating an intermediate byte list.

The [terminal operations](../io/tty.md) share this owner. `isTerminal`
queries any descriptor and is total on any thread. `terminalSize`
returns absence on ioctl failure. Raw mode changes save the terminal
settings once (60 bytes on Linux, 72 on Darwin) and restore them on leaving raw mode. The event registry
retains the saved block for the life of the program loop. Restore the
terminal at explicit exit, including exit inside a listener, and after
the exit notification on either normal or failed termination. Report a termios
failure by errno before changing the stored mode. These operations,
incremental decoding and mutable stream state belong to the program
thread. Reading the stored mode and decoding UTF-8 with replacement
cannot fail. Inspecting a descriptor for a new stream can fail. Terminal controls use
ANSI sequences and propagate write failures. Depth is 1, 4, 8 or 24
according to color overrides and terminal environment. No color count
less than two is valid.

## Stateless queries

`process.ts` declares the following functions of `process/__init__.mojo`. A
snapshot is taken once per call, with public conversion in Tsonic.

| Declaration | System source and errors |
| --- | --- |
| `parentNumber(): int32` | getppid, total |
| `userNumber(effective: boolean): uint32`, `groupNumber(effective: boolean): uint32` | getuid or geteuid and getgid or getegid, total |
| `groupNumbers(): uint32[]` | getgroups, include the effective group if absent. Preserve the system error on failure. |
| `monotonicTime(): int64` | Shared monotonic clock in nanoseconds |
| `processAge(): float64` | Shared system clock in seconds from the process start |
| `cpuNumbers(thread: boolean): int64[2]` | User and system microseconds from getrusage or Mach thread_info on Darwin for a thread |
| `resourceNumbers(): int64[16]` | getrusage for the process in ResourceUsage constructor order |
| `memoryNumbers(): int64[5]` | On Linux use resident bytes from /proc/self/statm and allocator bytes from mallinfo2. A native heap has no separately accounted V8 external storage or ArrayBuffers. |
| `memoryLimit(): int64`, `availableBytes(): int64` | On Linux read effective memory constraint and usage from cgroup files and the free bytes of node:os. Resolve the mount root from /proc/self/mountinfo. Apply finite cgroup v1 or v2 limits along the visible ancestor chain and account for usage at each level. No limit gives zero for the constraint. Cap available bytes at physical free memory. |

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
On Linux read the mask from `/proc/self/status` so a query never changes it.
Read signal names and numbers from the same host table as `node:os`.
Unknown names report `ERR_UNKNOWN_SIGNAL`. Match exact case in kill
and listener registration. Only child operations accept case variants.
Linux lacks `SIGBREAK`.
The program query tests compare ids and groups with Node. Native checks cover the clock, CPU snapshots, physical memory, aliases and mask preservation. They check
the process directory, a live environment, titles, memory limits, mask
round trips, invalid signal names and account lookup failure.

On Linux the executable path resolves `/proc/self/exe`. The title begins with
the first program argument. A title update sets the Linux thread name
and retains the full title on the program thread because the kernel name
holds at most 15 bytes. A lookup of the environment copies only the
requested text. Names come from the live `environ` array. As on Node,
an empty name and one containing `=` cannot store a variable. Reject
embedded NUL first. Emit a warning on descriptor 2
with its type, code, message and optional detail. Subscriptions belong
to the event group.

## Native rules

`programArguments` copies immutable startup arguments. `onFirstThread`,
`processNumber` and the direct numeric id queries use total host calls.
A valid clock id and local timespec make the monotonic clock query total.
These operations can run on any thread. A current-directory query can
also run on any thread using a call-local result and a thread-local error.
It raises on a system failure. The descriptor writer has thread-local
signal protection and no shared buffer. It may fail on an output error.
No call retains a slice or an environment pointer.

Access to mutable process settings and environment storage belongs to
the program thread. Mutations, process record reads and account lookups
propagate errors. Exit and abort check the first thread before calling
the terminal operation. Exit listeners run through the loop. Neither exit nor abort returns.
The abort operation calls libc abort to deliver SIGABRT. Mojo's trap
can deliver SIGILL. Check the signal from an installed child process
with core dumps disabled.
Getter operations on a `Defaultable` program state read initialized values
and cannot fail.

## Writes to a closed peer

`system/write.mojo` comes from globals-mojo. Its
[output design and measurements](https://github.com/tsoniclang/globals-mojo/blob/main/docs/web/console.md#output)
govern non-positioned writes. `writeDescriptor` calls `write_all`.
It advances over short writes, retries interruptions and reports the saved
error code, including EPIPE. The [closed-reader checks](https://github.com/tsoniclang/globals-mojo/blob/main/test/native/pipe.mojo)
exercise the direct and fallback paths, including blocked and pending SIGPIPE.

## Delivery

`src/process.ts` adapts [the event owner](../io/events.md#process-events)
to the public listeners. `src/process/native.ts` validates signals against the OS table.
Return an EventSubscription for each registration. Preserve the current
status on beforeExit and allow exit listeners to update the status.
Immediate exit skips beforeExit. Abort skips all listeners. A warning
carries its message, name, optional code and detail. A warning from an
Error uses its message and the type `Error`, with no code or detail. It ignores options.
Deliver queued warnings before beforeExit even if main returns without
another wait. As on Node 26.13.1, the built-in reporter writes each
warning on descriptor 2 before any added listener. Check the three
named warnings even when a listener receives all six calls. A failing
warning listener must leave subsequent warnings in order when the
uncaught listener allows execution to continue.

Reader and writer error listeners track the underlying descriptor.
A resize listens to SIGWINCH only for a terminal and compares the
new dimensions with the last reported pair. A non-terminal keeps the
listener until removal without installing a handler. Closing an output wrapper
leaves the signal disposition and process streams alone. Each signal
subscription restores the old disposition on final removal. Report
unavailable signals and system errors at registration. JavaScript follows
Node. Mojo coalesces repeated signals in a pending mask and dispatches
different signals in increasing number within each batch. Applications
must not count signals or rely on cross-signal arrival order. Test listeners
added and removed during delivery, repeated removal, self-removal
and release of captured owners.

Credential access belongs to `src/process/account.mojo` and cgroup
measurement belongs to `src/process/cgroup.mojo`. The native module lives in
`src/process/__init__.mojo`. Process primitives that workers must
never call check the thread and native worker identity first.
The shared worker identity check lives in `src/system/worker.mojo`.
Reject an unsupported credential operation before any account lookup.

### Files of process

- `src/process/__init__.mojo`
- `src/process/linux.mojo`, `src/process/darwin.mojo`
- `src/process/account.mojo`
- `src/process/cgroup.mojo`
- `src/process/events.ts`
- `src/process/native.mojo`
- `src/process/native.rules.json`
- `src/process/native.ts`
- `src/process/streams.ts`
- `src/process/environment.ts`
- `src/process/values.ts`
- `src/process.rules.json`
- `src/process.ts`

## Darwin arm64

Use pthread_main_np for main-thread identity. Use the shared system clock for
uptime, proc_pid_rusage for resident size, proc_pidpath for the executable and pthread_setname_np
for the bounded native thread name. Keep the full title in the common
state. Read process usage from getrusage and thread usage from Mach
thread_info. Normalize maximum RSS from bytes to KiB. Use the task's
resident size and allocator zone statistics for memory. Darwin has no
cgroup hierarchy. Its constrained memory answer is zero and available
memory includes free, inactive and purgeable pages from the same
HOST_VM_INFO reader used by `os.freemem()`. Account records and terminal size use the
Darwin ABI. The program thread holds the module mask lock across
`umask(0)` and immediate restoration, and takes the same lock for writes.
This serializes mask calls. Independent native file creation can still
observe the temporary mask. Keep the cgroup reader on Linux only.
