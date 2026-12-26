# High-level design of node-mojo

`node-mojo` supplies the installed library `node:` for Linux x86-64 and macOS arm64 with Mojo 1.3.0.
Programs import the same names as on JavaScript.

## 1. Public contract

[The node-js design](https://github.com/tsoniclang/node-js/blob/main/docs/design.md)
defines the common rules and intentional differences from Node. Its
[scope](https://github.com/tsoniclang/node-js/blob/main/docs/scope.md)
and linked scope pages define the modules, exports and complete signatures.
The failure points, ownership and aliases of those operations apply here.
[Differences of the targets](differences.md) include native numbers,
UTF-8 positions and the lifetime of main. The operating system supplies details the contract leaves open, such as error
text after a code. Only an operation impossible on this platform can be
absent from the completed library. The scope must identify it and give the
reason. An import then gets the ordinary missing-export diagnostic.

## 2. Shared files

`form.json` records a source commit and paths for each owner.
`scripts/take-form.mjs` takes the files from the sibling repositories
or the checkouts in `FORM_SOURCE` for node-js and `GLOBALS_MOJO` for
globals-mojo. `test/support/form.mjs` compares every byte at the recorded commits.
Correct portable Tsonic declarations and bodies in node-js. The provider takes
the files in the form, including the portable sources in section 9 of the node-js design.
The process snapshots and portable validation come from `process/values.ts`.
`process/streams.ts` supplies the common ReadStream and WriteStream
contracts. The endpoint adapters, terminal and event source are native.
In the file group, `fs/stats.ts` owns the value classes and the conversion from
native stat fields belongs in a different, private file. `path/parts.ts` in
the shared form owns ParsedPath. Local lexical helpers need a private path
distinct from that file. The byte check alone proves no public signature.

[globals-mojo](https://github.com/tsoniclang/globals-mojo/blob/main/docs/web/url.md)
owns the private URL parser and domain conversion. Take
`src/url/{authority,endpoint,host,ipv4,ipv6,list,parser,path,percent,query,record,setters}.ts`,
`src/text/{hex,utf8}.ts`, `src/url/__init__.mojo`,
`src/intl/icu.{ts,mojo,rules.json}`, `src/url/host.mojo` and `src/url/host.rules.json` together from that package.
The same source owns the shared network package and `src/system/errno.mojo`
for system error handling, `src/system/openssl.mojo` for library loading,
the shared crypto and compression code, `src/text/cstring.mojo` for borrowed C buffers,
`src/performance/clock.mojo` for the timeline, `src/text/clock.mojo` for the HTTP Date header,
`src/text/base64.mojo` for the Base64 alphabet and byte operations,
`src/system/write.mojo`, which protects pipe writes,
`src/timers/handles.mojo`, the callback timer and registration code,
`src/text/join.{ts,mojo,rules.json}` for one checked concatenation,
and `src/events/wake.mojo`, the loop signal adapter. Use the same
relative path in the owner and this package for every file in the form.
Correct all these files in globals-mojo only. The public classes follow [node:url](host/url.md).
The installed packages have no runtime dependency on each other.

## 3. Layers and dependencies

Use the [module map](design.md#2-module-map) of this implementation
and the [common module boundaries](https://github.com/tsoniclang/node-js/blob/main/docs/design.md#7-module-boundaries).
Values provide data and independent host operations. Delivery owns
events, timed work and byte streams. Services provide files, process
resources and data processing. Network services build on those layers.
Open flags, status and descriptor I/O belong in `system` below both
files and streams. Process and OS queries share its native record reads
and environment lookup. That layer also owns the native descriptor
writer and system error reporting independently of console and network.
HTTPS supplies the TLS policy to HTTP. HTTP sees only the effective
transport settings.

The compiler owns the loop of each thread, descriptor waits, workers,
timers, callback release and wake-ups. A detached call runs to completion
on the owning loop. After main the runtime waits for background tasks.
An owned event source or a handle alone does not keep the program alive.
The reference flag of a handle is observable but does not extend the
program lifetime. The runtime owns its ending and uncaught failure hooks.
The [event layer](io/events.md#process-events) owns the process listener
lists on the main loop. Process streams, warnings and system signals use
that layer without a dependency back into process.

The [shared network layer](https://github.com/tsoniclang/globals-mojo/blob/main/docs/network/design.md)
owns addresses, sockets, TLS and HTTP/1. Take its implementation files
by commit from globals-mojo. The shared TLS context binds session
resumption to the selected client certificate policy. Node options
supply that policy for TLS and HTTPS. Only this provider needs raw DNS
and HTTP/2.

- Tsonic owns exports, classes, validation, ordinary algorithms and the
  contracts for resources and asynchronous operations.
- Native files supply platform calls and loops over system operations.
  They use Mojo's standard library where its results meet the contract.
  File operations use libc through `std.ffi.external_call` because callers
  need the system error code. Digests use OpenSSL 3.
- The [target's library design](https://github.com/tsoniclang/tsonic-mojo/blob/main/docs/design/lld/06-libraries.md)
  governs native declarations and package discovery. The build links the
  source directory once under `tsonic_native/<package>`. The root and each
  folder of native modules have `__init__.mojo`. Imports within the package are relative.
  The root package checks the target at compile time. Each native module
  selects its ABI once. Separate the host files when the operations differ.
  Each external declaration has its implementation in the matching module
  and its facts in the adjacent rules file. Overloads share a name.

### Operating systems

Keep system details in the following owners under `src/`. The public
operations, including Windows path syntax in `node:path/win32`, are
independent of the host.

| Owner | Native operations |
| --- | --- |
| `__init__.mojo` and `system/errors.mojo` | Linux x86-64 or macOS arm64 target check, system error constants, paths and file failures |
| `system/__init__.mojo`, `system/descriptor.mojo` | `stat` layout, file flags, mode bits, positioning and descriptor operations |
| `system/context.mojo` | libc environment, current directory and dynamic symbol lookup |
| `system/worker.mojo` | Unix socket credentials, descriptor inheritance and parent loss through `PR_SET_PDEATHSIG` or a dispatch process source |
| `child_process/launch.mojo`, `child_process/pump.mojo`, `child_process/system.mojo` | Native spawn actions and pipes, child status through a pidfd on Linux or a private kqueue on macOS, waiting and signals |
| `worker_threads/frames.mojo`, `worker_threads/native.mojo` | Unix socket pairs, process number, `msghdr` and `SCM_RIGHTS` |
| `fs/__init__.mojo`, `fs/file.mojo`, `fs/handle.mojo`, `fs/tree.mojo`, `fs/copy.mojo` and `fs/transfer_{linux,darwin}.mojo` | Host file and directory layouts, flags and clocks, Linux `copy_file_range` and Darwin `fcopyfile` |
| `fs/inotify.mojo`, `fs/inotify_linux.mojo` and `fs/fsevents.mojo` | [File watches](io/fs.md#file-watches) use inotify on Linux. On [Darwin](io/fs.md#darwin-arm64) use kqueue for one file and FSEvents for a folder tree |
| `stream/descriptor.mojo`, `stream/native.mojo` | Polling, file and pipe reads, socket sends and shutdown |
| `os.ts`, `os/constants.ts`, `os.mojo` and `system/os_{linux,darwin}.mojo` | Identity, interfaces, processors, uptime and memory. Linux uses affinity, sysinfo and procfs. Darwin uses sysctl and Mach |
| `process.ts`, `process/__init__.mojo`, `process/linux.mojo` and `process/darwin.mojo` | Process and thread identity and usage. Linux uses procfs and getrusage. Darwin uses proc_pid_rusage and Mach |
| `process/native.mojo`, `events/registry.mojo` | Host termios and window-size layouts, raw mode, terminal ioctls and standard descriptors |
| `readline/edit.mojo` | glibc or libSystem locale handles and terminal column widths |
| `performance/clock.mojo`, `system/clock.mojo` | Native clock and process start time from globals-mojo |
| `events/signals.mojo` | Linux eventfd or macOS EVFILT_SIGNAL, pending mask and saved dispositions. `system/signals.mojo` supplies names and numbers |
| `process/account.mojo` | Host user and group records and credential calls |
| `process/cgroup.mojo` | Linux `/proc/self/cgroup`, `/proc/self/mountinfo` and memory controller files of cgroup v1 and v2 |
| `system/openssl.mojo` | OpenSSL 3 library loading and native loader flags |
| `crypto/native.mojo` | `getrandom` on Linux, `arc4random_buf` on macOS, OpenSSL operations |
| `crypto/algorithms.mojo`, `crypto/derivation.mojo`, `crypto/functions.mojo`, `crypto/hash.mojo`, `crypto/signing.mojo`, `crypto/kdf.mojo`, `crypto/keys.mojo`, `crypto/material.mojo`, `crypto/pkey.mojo`, `crypto/transform.mojo` | Symbol calls into the loaded OpenSSL libraries |
| `network/address.mojo`, `network/socket.mojo`, `network/context.mojo`, `network/selection.mojo`, `network/tls.mojo`, `tls/peer.mojo` | [Shared socket and TLS platform calls](https://github.com/tsoniclang/globals-mojo/blob/main/docs/network/design.md#platform-boundary), host resolver and socket ABI, OpenSSL 3 |
| `dns/channel.mojo`, `dns/native.mojo` | c-ares from `system/libraries.mojo`, resolver events and numeric network address conversion |
| `http2/engine.mojo`, `http2/frames.mojo` | nghttp2 from `system/libraries.mojo` and its native callbacks |
| `streams/brotli.mojo`, `streams/compression.mojo`, `zlib/brotli.mojo`, `zlib/zstd.mojo` | Host names from `system/libraries.mojo` and loading for Brotli, zlib and Zstandard |
| `text/cstring.mojo` | Length and conversion of borrowed C strings |
| `text/clock.mojo` | Host calendar layout, `gmtime_r` and the real-time clock |
| `system/errno.mojo` and `system/libraries.mojo` | The [shared platform tables](https://github.com/tsoniclang/globals-mojo/blob/main/docs/design.md#4-shared-platform-operations) supply error numbers and library names for both packages |
| `system/write.mojo` and `intl/icu.mojo` | [Shared native bindings](https://github.com/tsoniclang/globals-mojo/blob/main/docs/design.md#5-native-files) for protected writes and ICU loading |

## 4. Directories

The [implementation status](state.md) lists checks by group. A file
is at most 600 lines, a function at most 60 lines with at most five inputs.
Count authored inputs, excluding the receiver and the loop or state
the compiler supplies. Only public signatures fixed by the common
form and callbacks fixed by a native API can exceed five inputs.
The structure check identifies the file, function and arity in each case. A folder holds at most 20
units directly. An implementation, native file, rules and expected output
with one stem count as one unit. Subfolders and `__init__.mojo` do not count. The exception
is `src` with 28 units. Its public names are the import paths of the 28
top-level Node modules. Private entries belong in subject folders.

The [module map](design.md#2-module-map) gives the dependencies,
public files and owners of every source file, script and test. The
parts named by the map list the files of each module. Keep related
groups of three or more files with the same leading word under
a subject folder.

At the root `tsonic.json` identifies the package, target and private
modules. `package.json` names the npm package `@tsonic/node-mojo`.
`pixi.toml` names native dependencies. `form.json` pins the
shared files. The design pages in `docs/host`, `docs/io` and `docs/net`
describe host services, I/O and network protocols respectively.

## 5. Resources and errors

- The operation that acquires a temporary descriptor, directory stream or
  allocation releases it once on every exit. An operation returning a handle
  transfers that responsibility to its documented owner. Shared process
  streams stay open when a wrapper closes.
- System errors use `CODE: text` with the call and path where applicable.
  The shared error table gives the name for `errno`. Save errno before a conversion, allocation or cleanup.
  [Writes](host/process.md) report EPIPE on a closed pipe or socket.
- A path or name containing U+0000 fails with `ERR_INVALID_ARG_VALUE` before
  it reaches C. `existsSync` returns false for any such failure. Invalid
  UTF-8 bytes from the system become U+FFFD.
- A synchronous call may block. A task delivers even validation failures in
  the task and uses [the target loop](io/tasks.md) to wait. A native state
  is a `Defaultable` struct in the native module. The backend supplies it
  by mutable reference after the optional loop and before declared arguments.
  Each thread gets one instance per struct on first use, released with its loop.
- Each operation states its thread rule. Process exit belongs to the program
  thread. Sharing an endpoint does not grant permission to invoke a callback
  on a different thread.

## 6. Coverage

[Common exclusions](https://github.com/tsoniclang/node-js/blob/main/docs/HLD.md#excluded-node-modules)
apply on every target. No further exclusion is approved for this provider.
The module map names the expected modules. Every signature must match,
every common client must pass and every public declaration must be used.

## 7. Tests

The [reference runner](https://github.com/tsoniclang/node-js/blob/main/docs/design.md#6-tests)
owns the clients, fixtures, output and Node controls. Select this package
through `TSONIC_PROVIDER` and `tsonic-mojo/test/support/client.mjs`
through `TSONIC_DRIVER`. Build and run each unchanged client with the
installed library. `test/support/language.mjs` calls the JavaScript
structure checker, `test/contract/scope.mjs` and
`test/support/run.mjs` in the node-js checkout chosen by `NODE_JS` or in
the sibling node-js checkout. These checks read the current checkout directly. Clients live in `contract/cases`
and generators in `test/support`. Reject duplicate client names. Only clients which pass all checks
count towards declaration coverage.
Repeat the abort and terminal clients against the built executable.

Check both scopes against the same public inventory in both directions,
including every overload, field order, access, ownership, origins and
abilities. Compare path syntax, files, results and error codes with Node.
Native tests use the driver checkout’s runtime sources under the same
`tsonic_runtime` package name as installed clients.
The same runner builds one program from `test/support/modules.mjs` and
`test/support/modules.mojo`. Enumerate the Mojo files of that runtime and the
two provider source trees. Import each module including packages and
exercise an operation in each implementation. A module declaring only
traits needs a qualified reference. An empty package marker needs only its import.
The checker requires a call in the source to each module defining a function or struct.
Include system error text via both providers and the Mojo
standard library so that incompatible C declarations meet in one build.
Every module page justifies failure and thread rules. Verify them and
the lifetime of loans and handles with native and installed probes.
node-js `test/support/paths.mjs` supplies both generated path comparisons. The
installed runner exercises the real package without stand-ins. With
`--platform` it runs every [platform case](design.md#files-of-platform)
including checks for worker identity and parent loss, file metadata,
dangling links, terminal reads, process events, socket lifetime, number
boundaries and generated path suffix comparisons. `test/support/language.mjs` also runs
`test/network/pressure.mjs` for the Linux [listener checks](net/net.md#proof)
and the installed [HTTP](net/http.md#native-rules-and-proof) and
[HTTPS](net/https.md#native-rules-and-proof) clients.
The two restricted processes use systemd's per-service descriptor and
address family limits. No settings change outside the test processes. No provider-only case contributes to
common declaration coverage.
Use bounded memory, swap, tasks, output and time for every build and run.
