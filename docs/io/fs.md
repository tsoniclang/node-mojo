# node:fs

`fs.ts` owns the public overloads. `fs/options.ts` and `fs/stats.ts`
supply the reference option and snapshot classes. `fs/from-native.ts`
converts metadata for the synchronous and [task](tasks.md) forms.
`fs/__init__.mojo` implements the declarations with `fs/file.mojo` and
`fs/tree.mojo`. `fs.rules.json` records effects.

## Functions

| Export | Way in Mojo |
| --- | --- |
| `statSync`, `lstatSync` | One `stat` or `lstat`, without a preliminary access query. With `throwIfNoEntry` false, ENOENT returns null and ENOTDIR fails for both calls. `test/native/fs.mojo` checks all four results. `test/platform/fs.ts` also checks ENOTDIR for `statSync`. Save errno before formatting any error. The snapshot supplies the mode, int64 size and modification time in seconds and nanoseconds. The Tsonic conversion computes `mtimeMs` as `seconds * 1000 + nanoseconds / 1000000`. |
| `existsSync` | One `access(F_OK)` follows links. A path with NUL or a failed query gives false. |
| `readFileSync` | `open`, `fstat` for the size to reserve, `read` until the end. The text form keeps a byte order mark. A folder fails in `read` with `EISDIR`. Use the same encoding names as Node for both file read forms. |
| `writeFileSync`, `appendFileSync` | `open` with create and truncate or append, mode 0666 before the process mask. Write the supplied UTF-8 bytes or lent byte slice directly, respecting slice offsets. Use [pipe protection](../host/process.md#writes-to-a-closed-peer) on closed peers. |
| `copyFileSync` | the target gets the mode of the source. The same file twice does nothing. Use `copy_file_range` on Linux and `fcopyfile` with COPYFILE_DATA on Darwin. Use the shared read/write loop for streams and unsupported transfers. |
| `mkdirSync` | Try `mkdirat` from `AT_FDCWD` with mode 0777 before the mask. In recursive mode, create missing parents on ENOENT and retry. Accept an existing directory and report EEXIST for an existing file. The options form gives the first directory created recursively, otherwise null. |
| `mkdtempSync` | `mkdtemp` of the supplied path prefix with `XXXXXX`, with exclusive creation |
| `readdirSync` | `opendir`, `readdir`, `closedir`; without `.` and `..`, in the order of the file system |
| `realpathSync` | `realpath` resolves parent links and gives an absolute path |
| `renameSync`, `symlinkSync`, `unlinkSync` | `rename` reports EXDEV across volumes. Use `symlink` and `unlink` directly and report a missing path at unlink. |
| `accessSync`, `chmodSync`, `linkSync`, `readlinkSync`, `rmdirSync`, `truncateSync` | Use the corresponding host operation after validating any signed length. Readlink grows its buffer only on a full read. |
| `chownSync`, `lchownSync`, `utimesSync`, `lutimesSync` | Preserve the follow-link choice for ownership changes and `utimensat`. Reject nonfinite times. A negative value selects the current wall clock in whole milliseconds. Read CLOCK_REALTIME once if either input is negative. |
| `statfsSync` | One statfs call, with the exact counts in the shared StatFs snapshot. |
| `readdirEntriesSync`, `opendirSync` | Use the same directory traversal and keep entry names and kinds. Resolve an unknown kind by a relative stat. Close the directory on failure, exhaustion and early exit. Recursive results retain their relative paths. |
| `cpSync` | Honor recursion, symlink, timestamp and overwrite options. Reject conflicting link policies before copying. |
| `globSync` | Enumerate from the requested working directory using [path matching](../host/path.md) and exclusions. |
| `openSync`, `readSync`, `writeSync`, `closeSync` | FileHandle owns the descriptor. An explicit position selects pread or pwrite without changing the cursor. Return the number transferred, with zero at EOF. Never retain the lent buffer. |
| `rmSync` | below |

## Additional native declarations

`fs/__init__.mojo` owns the following primitives. All take a text path
first. A failure of the named operation raises its system code. Embedded
NUL raises `ERR_INVALID_ARG_VALUE` before a system call. All operations
use call-local storage and the thread rules below.

| Declaration after the path | System operation |
| --- | --- |
| `makeFolder(parents: boolean): string \| null` | mkdir. Return the first created path only in recursive mode. |
| `accessPath(mode: uint32): void` | access with the supplied permission bits |
| `changeMode(mode: uint32): void` | chmod |
| `changeOwner(uid: int32, gid: int32, follow: boolean): void` | chown or lchown |
| `changeTimes(atime: float64, mtime: float64, follow: boolean): void` | utimensat in seconds, AT_SYMLINK_NOFOLLOW for links. Reject unrepresentable times. |
| `makeHardLink(destination: string): void` | link |
| `readLink(): string` | readlink |
| `removeFolder(): void` | rmdir |
| `truncateFile(length: int64): void` | truncate |
| `fileSystemNumbers(): int64[7]` | statfs in the constructor order of StatFs |
| `directoryKinds(kinds: mut<uint8[]>): string[]` | opendir, readdir, closedir. Return immediate names and matching d_type bytes in one pass. Use fstatat with AT_SYMLINK_NOFOLLOW for DT_UNKNOWN. |

The blocking forms own no state between calls. Work items can call them
without a loop. Directory traversal owns the returned arrays, and
`directoryKinds` retains no loan of its output parameter.

## rm

1. `lstat`. A missing path is `ENOENT`, or nothing with `force`.
2. A folder without `recursive` is `EISDIR`.
3. A file or a link is removed with `unlink`. A link is never followed.
4. A folder is opened with `O_NOFOLLOW`, and its entries are removed relative to this descriptor (`openat`, `unlinkat`), so a folder that is replaced by a link while this runs is not entered. With `force`, an entry that is already gone is no error.

The walk has one open descriptor for each level of the tree.

## Rules

Each blocking operation may run on any thread. It has its own buffers,
uses thread-local errno and acquires its own temporary descriptors and
directory streams. An open handle keeps its descriptor until the last
outstanding operation finishes. Save errno before closing. Every operation
that can report a system failure raises with its code, except `pathExists`,
which consumes every error as false. Functions read lent input only
during the call. No native operation invokes the program.

`fstat` after open reserves a buffer for file contents using the opened
descriptor. A separate access query would race the open. Convert a byte
buffer to text once, replacing invalid UTF-8. The checked text forms
use `fs/from-native.ts` to validate a nonempty text encoding through
`buffer/encoding.ts`. Map an unknown name to ERR_INVALID_ARG_VALUE,
as required for a file option. The native read decodes UTF-8 directly.
Use the same `NativeDecoder` as `node:string_decoder` for every other
encoding, passing the file as one final chunk. Decode a task result on
the worker. Copy file bytes directly
between descriptors where possible. A test removes only its own temporary
tree under `.temp` and checks that a link into an adjacent tree is removed
without touching its target.

File streams and watch subscriptions use the shared stream and event
owners. The core file calls do not provide substitute stream handles.

## File handles

The public `FileHandle` in `fs.ts` owns one private `FileHandleHandle`.
`fs/handle.ts` declares its calls, `fs/handle.mojo` provides the operations
and `fs/handle.rules.json` describes their effects. Read an optional mode
as 0666 when absent. For open and chmod pass the full uint32
mode to native mode_t. The kernel selects its permission bits.
In particular 4096 clears every execute bit and 65535 sets all three.
The position and length checks accept every nonnegative int64.
Kernel limits report their actual error inside an asynchronous task. The same
flags and modes apply to `open` and `openSync`. Set close-on-exec.
Validate position and length in `fs/from-native.ts` for both forms.

The handle belongs to the program thread. Its slot holds an optional
`ArcPointer` to the descriptor. Each accepted worker keeps a reference
until its own operation finishes or is dropped. The first close empties
the slot immediately so new operations fail with EBADF. When no worker
remains, the caller of `closeSync` closes the descriptor directly and
`close` submits the close through the pool. Otherwise the last worker
closes it. Releasing an unclaimed open result also closes its descriptor.
There is no descriptor table.

On Mojo, if a worker still holds the descriptor, `closeSync` returns
immediately. The last worker closes it so the system cannot reuse its
number while an operation still needs it. Only a later call to `close`
can report a failure of that deferred close.

Every asynchronous closer has its own result. A single wait shared by
all callers would lose completion when one waiting task is dropped.
The runtime lock guards the completed status and the list of senders.
Each pending sender receives the same result once, including the second
simultaneous close. A later close sees the completed status. Test with
an outstanding read and also with an abandoned first close.

Only borrowed bytes of a synchronous call reach `read`, `pread`, or the
writer. A null position uses the cursor and a supplied position leaves it
unchanged. Return the actual count even on a short operation. A positioned
write uses `pwrite`, which cannot write to a pipe. The ordinary cursor form
uses the [shared signal protection](../host/process.md#writes-to-a-closed-peer).
An accepted task owns its input bytes or text. A read task allocates its
own result and shrinks it to the count read. Use `fstat` for a handle
snapshot, `ftruncate` for its length and `fsync` for synchronization.

A synchronous operation can fail on invalid input or a system error.
The closed query reads the slot and cannot fail. Drop closes quietly.
All task starters only submit owned work or register a completion, so
none raises directly. Validation runs inside the task and workers report
failures through the pending result. None retains a loan or invokes
program code.

The installed `test/platform/handle-release.ts` drops the initial close
waiter, verifies immediate refusal of new work, waits with another close
and verifies the final state.

## Directory and copy policies

`fs/walk.ts` owns traversal state shared by the synchronous and waiting
clients. Relative names are based on the requested root. Recurse into
directories and keep links as entries. For glob, start at the literal
directory prefix, descend only as far as the pattern needs, skip excluded
directories and apply `matchesGlob` to names within the root. No directory
stays open across a yield.

Resolve each directory path once per visit. The first lookup uses the
supplied root unchanged. A literal glob prefix already follows the path
rules. A child name from the directory scan has no slash and is never
`.` or `..`. Append it directly to the relative parent, preserving a
root slash and omitting a single dot prefix. Check a root containing
repeated slashes and `..`, and real names containing adjacent dots.

`fs/options.ts` supplies the common checked copy settings. In
`fs/copy.ts` the two symlink choices form a `CopyLinks` value within
an owned `CopyPolicy`. Its constructors store booleans only. They cannot
fail, retain loans or enter user code and work on any thread. The same
policy runs in the caller for `cpSync` and moves into one worker job for
`cp`. Check options inside the task before scheduling the job.

`fs/copy.mojo` performs the same recursive system operations for `cpSync`
and the pool job of `cp`. Read file identity before overwriting. Reject
identical files and destinations below the source. Resolve the nearest
existing destination parent before this check. Even through a directory
alias, report `ERR_FS_CP_EINVAL` before creating any part of the copy.
Otherwise the traversal can copy its own output until paths are too long.
Reject conflicts between directory and nondirectory entries.
Create missing parents and merge directories. Reject FIFOs and sockets.
Without force, leave an existing nondirectory destination untouched or report
`ERR_FS_CP_EEXIST` when requested. By default preserve links and resolve
relative targets against their source parent. A verbatim copy uses the
written target. Both `cpSync` and the task form preserve a dangling link
without asking the filesystem to follow it. This applies equally to
the source itself and to a link inside a directory. Dereferencing follows the target and conflicts with
verbatim copy. Preserve file timestamps on request. Use only per-call state
and propagate saved system errors.

## Watches and stream handles

Pin the common `src/fs/streams.ts`. It checks the encoding,
orders the range and supplies the default flags. Pass the
path, flags and options to `src/fs/stream-open.ts`. It calls `validatePosition` from
`fs/from-native.ts` and passes uint32 modes directly. The native stream owner in
`stream/native.ts`, `stream/native.rules.json` and `stream/native.mojo`
keeps the open request with the NativeStream on the program loop.
Store the path, flags, mode and automatic close decision first, then
apply the start, end and high-water mark before adoption.
Creating a request does no I/O and cannot fail. Reject a NUL in the path at
construction. Flag errors and operating system failures belong to
the open job. Honor explicit positions, the inclusive end, mode and
automatic close. Refuse a zero read high-water mark before opening as required by
section 4 of the common design. A write mark of zero remains valid.

The Tsonic port starts the pool open on adoption. The one open result
wakes the first waiting read, write or end. Keep an open failure as
the stream error. Canceling the open task releases even a descriptor
that arrives later. An automatic close releases the descriptor at EOF,
end or error. With autoClose false an explicit close or the last
owner releases it. Verify cancellation while opening, a waiting write
to an absent parent, and explicit close after failure in the shared
stream client.

The inclusive end limits a named pipe just as it limits a regular file.
With an explicit start, including zero, the system rejects a positioned
pipe read or write with `ESPIPE`. The shared `fs/streams.ts` checks
both directions and a one-byte range. In `test/platform/fs.ts` count
descriptors for each named pipe in `/proc/self/fd` (Linux only) after
EOF, a read error and explicit close with each automatic close setting.
Node can complete close asynchronously. These immediate descriptor counts
are specific to Mojo. Use both ends of one named pipe to check that
closing the reader leaves the writer open, then that `EPIPE` releases
only an automatic writer. Check an offset above 2^53 on a small regular file.

### File watches

Pin `src/fs/watcher.ts` from node-js. Its change and error subscriptions
use `EventSubscription`. In `src/fs/watch-handles.ts` the handle keeps a
shared `Source` with a native watch and separate lists for changes and
errors. In `src/fs/watch.ts`, `watchSource` owns the receive task.
The task keeps the native watch and a weak reference to the source.
The last source owner closes the watch. Closing stops a
waiting read and all future callbacks, even later listeners in the
current snapshot. A failed read reaches the error listeners before
close. In their absence it reaches the program's uncaught hook. The
promises iterator opens the same source on first use, reads on demand
and closes in `finally`. The persistent setting does not extend main.

`src/fs/inotify.mojo` and the declarations and rules beside it implement
the shared handle. Select inotify_linux.mojo or fsevents.mojo at compilation.
On Linux allocate one close-on-exec nonblocking inotify
descriptor, a map from watch number to relative path and one buffer
for complete kernel records. Wait only after EAGAIN and interrupt the
loop's outstanding wait before closing the descriptor once. Linux drops
all its watches on close. Neither callbacks nor iteration use another
event queue. Each record reports `change` for data or attribute changes
and `rename` for changes of name or directory membership. A file watch
supplies the last component. A directory watch supplies the path
relative to its root. A kernel queue overflow fails the watch explicitly.

For the native Mac event stream see [Darwin arm64](#darwin-arm64).

On Linux, register each directory under a recursive root before reading it. Reuse
the directory scan with file kinds. Never descend through a child
symlink. The parent watch covers changes to the link. The initial walk
registers existing directories silently. After creation or move into
the tree the walk also reports each discovered name once. Retain its
traversal cursor across calls. A removed or moved-out directory releases
its subtree with `inotify_rm_watch`. A failed registration such as ENOSPC
aborts the whole watch and closes the descriptor even partway through
a tree. Do not rely on a particular number of notifications.
Pass the pointer to the name in a live dirent to fstatat, openat
and unlinkat. Their C signatures must agree with the socket file
checks and cleanup in the same program. The combined native program
watches and removes a temporary directory alongside those operations.

The initiating loop delivers all events. Registration, the event read
and the readiness wait may fail. Their inputs do not cross a wait by
borrow. Inspecting the closed flag and transferring the name are local
and total. Closing an already closed watch does nothing. No native call
invokes a listener. The callback task yields after 32 records. Check
recursive delivery on existing and moved directories, immediate close
inside a listener, early iterator return, overflow and partial failure.

Use `src/system/descriptor.mojo` for open flags, metadata, descriptor
lifetime primitives, direct and positioned transfers and whole reads.
These operations share the same ABI with file streams and the process
and OS queries. Use `src/fs/file.mojo` for whole writes and copies and
`src/fs/tree.mojo` for directory operations. System error constants and file-specific messages belong to
`src/system/errors.mojo`, importing the common errno and error text
helpers from `src/system/errno.mojo`. Use `src/system/__init__.mojo` as package
root. Group the copy options into one typed record for both forms.

### Files of fs

- `src/fs/__init__.mojo`
- `src/fs/copy.mojo`
- `src/fs/copy.rules.json`
- `src/fs/copy.ts`
- `src/fs/file.mojo`
- `src/fs/transfer_linux.mojo`, `src/fs/transfer_darwin.mojo`
- `src/fs/from-native.ts`
- `src/fs/handle.mojo`
- `src/fs/handle.rules.json`
- `src/fs/handle.ts`
- `src/fs/options.ts`
- `src/fs/promises.mojo`
- `src/fs/promises.rules.json`
- `src/fs/promises.ts`
- `src/fs/stats.ts`
- `src/fs/stream-open.ts`
- `src/fs/streams.ts`
- `src/fs/tree.mojo`
- `src/fs/walk.ts`
- `src/fs/inotify.mojo`
- `src/fs/inotify_linux.mojo`
- `src/fs/fsevents.mojo`
- `src/fs/inotify.rules.json`
- `src/fs/inotify.ts`
- `src/fs/watch-handles.ts`
- `src/fs/watch.ts`
- `src/fs/watcher.ts`
- `src/fs.rules.json`
- `src/fs.ts`

## Darwin arm64

Use the 64-bit Darwin directory entry offsets and the Darwin flags for
fstatat and unlinkat. Keep descriptor-relative removal and the same
no-follow rule as on Linux. Use the descriptor module for file identity,
size and timestamps. Read the native statfs record, including its two
path buffers, and project its type, block size and five counts in the
same order as on Linux. Keep destination permissions separate from
data transfer. Propagate partial transfer errors.

For a single file use one EVFILT_VNODE registration on a private
kqueue. For a directory start one FSEvents stream at the resolved root
from the current event ID with FileEvents, NoDefer and WatchRoot. Load
CoreServices and CoreFoundation by absolute framework path. A serial
dispatch queue copies paths and flags under a lock and rings an
EVFILT_USER wakeup. Only the loop delivers changes. Filter to immediate
children unless recursive. Report names relative to the resolved root.
Creation, removal and renaming produce rename. Content and attribute
changes produce change. Deliver both when both occur. FSEvents can
report a recent creation before the change to an existing file. Check
the change separately from that earlier rename. A dropped batch
or MustScanSubDirs ends the watch with the overflow error. Stop,
invalidate and release the stream and drain the dispatch queue before
releasing callback storage or closing the wake descriptor.

Exercise a directory with 400 files under a 256 descriptor limit.
Check that startup is quiet and replacing a file preserves later changes.
