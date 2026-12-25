# High-level design of node-mojo

`node-mojo` supplies the installed library `node:` on Linux x86-64 with Mojo 1.3.0.
Programs import the same names as on JavaScript.

## 1. Public contract

[The node-js design](https://github.com/tsoniclang/node-js/blob/main/docs/design.md)
defines the common rules and intentional differences from Node. Its
[scope](https://github.com/tsoniclang/node-js/blob/main/docs/scope.md)
and linked scope pages define the modules, exports and complete signatures.
The failure points, ownership and aliases of those operations apply here.
[Differences of the targets](differences.md) include native numbers,
UTF-8 positions and the lifetime of main. Linux supplies details the contract leaves open, such as error
text after a code. Only an operation impossible on this platform can be
absent from the completed library. The scope must identify it and give the
reason. An import then gets the ordinary missing-export diagnostic.

## 2. Shared files

`form.json` records a source commit and paths for each owner.
`scripts/take-form.mjs` takes the files from the sibling repositories
or the checkouts in `FORM_SOURCE` for node-js and `GLOBALS_MOJO` for
globals-mojo. `test/support/form.mjs` compares every byte at the recorded commits. A change to portable Tsonic or a shared
declaration file belongs in node-js. Each implementing group takes the files
it uses, including the portable sources in section 9 of the node-js design.
The process snapshots and portable validation come from `process/values.ts`.
In the file group, `fs/stats.ts` owns the value classes and the conversion from
Linux stat fields belongs in a different, private file. `path/parts.ts` in
the shared form owns ParsedPath. Local lexical helpers need a private path
distinct from that file. The byte check alone proves no public signature.

[globals-mojo](https://github.com/tsoniclang/globals-mojo/blob/main/docs/web/url.md)
owns the private URL parser and domain conversion. Take
`src/url/{authority,host,ipv4,ipv6,list,parser,path,percent,query,record,setters}.ts`,
`src/text/{hex,utf8}.ts`, `src/url/__init__.mojo`,
`src/intl/icu.{ts,mojo,rules.json}`, `src/url/host.mojo` and `src/url/host.rules.json` together from that package.
The same source owns `src/network/__init__.mojo` and `src/system/errno.mojo`
for system error handling, `src/text/cstring.mojo` for borrowed C buffers,
`src/text/clock.mojo` for the HTTP Date header,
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
files and streams. Process and OS queries use the same low-level reads
for Linux system records. The system layer owns the Linux descriptor
writer and system error reporting independently of console and network.
HTTPS supplies the TLS policy to HTTP. HTTP sees only the effective
transport settings.

The compiler owns the loop of each thread, descriptor waits, workers,
timers, callback release and wake-ups. A library never drains the loop
when main ends. A program waits in main for the work it needs.
The reference flag of a handle is observable but does not extend the
program lifetime.

The [shared network layer](https://github.com/tsoniclang/globals-mojo/blob/main/docs/network/design.md)
owns addresses, sockets, TLS and HTTP/1. Take its implementation files
by commit from globals-mojo. Only this provider needs raw DNS and HTTP/2.


- Tsonic owns exports, classes, validation, ordinary algorithms and the
  contracts for resources and asynchronous operations.
- Native files supply platform calls and loops over system operations.
  They use Mojo's standard library where its results meet the contract.
  File operations use libc through `std.ffi.external_call` because callers
  need the system error code. Digests use `libcrypto.so.3`.
- The [target's library design](https://github.com/tsoniclang/tsonic-mojo/blob/main/docs/design/lld/06-libraries.md)
  governs native declarations and package discovery. The build links the
  source directory once under `tsonic_native/<package>`. The root and each
  folder of native modules have `__init__.mojo`. Imports are relative.
  One compile-time assertion in the root package requires Linux x86-64.
  The stat layout, system record offsets and constants use that ABI.
  Each external declaration has its implementation in the matching module
  and its facts in the adjacent rules file. Overloads share a name.

### Linux only

Keep system details in the following owners under `src/`. The public
operations, including Windows path syntax in `node:path/win32`, are
independent of a port to macOS.

| Owner | Linux only |
| --- | --- |
| `__init__.mojo` and `system/errors.mojo` | Linux x86-64 target check, system error constants, paths and file failures |
| `system/descriptor.mojo` | `stat` layout, file flags, mode bits, positioning and descriptor operations |
| `fs/file.mojo`, `fs/tree.mojo` and `fs/` | `statfs` and `dirent` layouts, `AT_*` values, clock numbers and `copy_file_range` |
| `os.ts` and `os.mojo` | Linux identity and constants, `uname`, `getifaddrs` and `AF_PACKET` layouts, `sched_getaffinity`, `sysinfo`, `CLOCK_BOOTTIME`, `sysconf` numbers, `/proc/meminfo`, `/proc/stat` and `/proc/cpuinfo` |
| `process.ts` and `process/__init__.mojo` | Linux identity, `gettid`, `prctl`, `RUSAGE_THREAD`, `getrusage` layout, `mallinfo2`, `environ` lookup, clock and `sysconf` numbers, `/proc/self/{stat,statm,status,exe}` |
| `process/account.mojo` | glibc user and group records and credential calls |
| `process/cgroup.mojo` | `/proc/self/cgroup`, `/proc/self/mountinfo` and memory controller files of cgroup v1 and v2 |
| `crypto/__init__.mojo` | `getrandom`, `libcrypto.so.3` and Linux loader flags |
| `network/{address,socket,context,selection,tls,openssl}.mojo` | [Shared socket and TLS platform calls](https://github.com/tsoniclang/globals-mojo/blob/main/docs/network/design.md#platform-boundary), Linux resolver and socket ABI, OpenSSL 3 loading |
| `text/clock.mojo` | glibc calendar layout, `gmtime_r` and the real-time clock |
| `system/errno.mojo` | `std.ffi` thread error, glibc `strerrorname_np`, `strerror` and system error text |
| `system/write.mojo` and `intl/icu.mojo` | [Shared Linux bindings](https://github.com/tsoniclang/globals-mojo/blob/main/docs/HLD.md#linux-only) for protected writes and ICU loading |

## 4. Directories

The [implementation status](state.md) lists unfinished groups. A file
is at most 600 lines, a function at most 60 lines with at most five inputs.
Count authored inputs, excluding the receiver and the loop or state
the compiler supplies. Only public signatures fixed by the common
form and callbacks fixed by a native API can exceed five inputs.
The structure check identifies the file, function and arity in each case. A folder holds at most 20
units directly. An implementation, native file, rules and expected output
with one stem count as one unit. Subfolders do not count. The exception
is `src` with 28 units. Its public names are the import paths of the 28
top-level Node modules. Private entries belong in subject folders.

The system, console and intl packages have a private `__init__.mojo`.
The tree below identifies the files supplying the initial public group.
The module pages name additions and the paths of private files.

    tsonic.json                 node:, target mojo and private helpers
    package.json                @tsonic/node-mojo
    form.json
    scripts/take-form.mjs
    docs/
        HLD.md, design.md, state.md, differences.md
        host/                   path, os, process, crypto, url, console and host services
        io/                     fs, tasks, streams and input/output services
        net/                    sockets, DNS, TLS and HTTP
    src/
        __init__.mojo           package root
        path.ts                 Linux paths
        path/parts.ts           shared ParsedPath
        path/lexical.ts         common lexical operations
        path/glob.ts            pattern matching
        path/posix.ts           POSIX surface
        path/win32.ts           Windows surface
        path/win32root.ts       drive and share roots
        os.ts, os.mojo, os.rules.json
        os/constants.ts         signal, errno and priority tables
        os/values.ts            shared snapshots
        process.ts, process/__init__.mojo, process.rules.json
        process/account.mojo            process credential lookup and changes
        process/cgroup.mojo             mounted memory controller hierarchy
        system/context.ts, system/context.mojo, system/context.rules.json
        process/values.ts       shared snapshots and validation
        system/write.mojo               write protection for Linux descriptors
        fs.ts, fs.rules.json
        fs/__init__.mojo        native fs package
        fs/promises.ts, fs/promises.mojo, fs/promises.rules.json
        fs/handle.ts, fs/handle.mojo, fs/handle.rules.json    descriptor lifetime and operations
        fs/copy.mojo            file tree copy
        fs/walk.ts              directory traversal and glob selection
        fs/stats.ts             shared snapshots
        fs/options.ts           shared options and validation
        fs/from-native.ts       conversion of Linux stat and directory fields
        url.ts                  URL classes and conversions
        url/parts.ts            common Node value classes
        url/params.ts, url/params.mojo, url/params.rules.json    shared URL handles
        url/legacy.ts           legacy URL operations
        crypto.ts, crypto/__init__.mojo, crypto.rules.json
        system/errno.mojo       shared errno and C error text
        text/base64.mojo          shared Base64 byte groups
        text/join.ts, text/join.mojo, text/join.rules.json    shared byte concatenation
        text/cstring.mojo         bounded C buffers and external text
        system/errors.mojo           constants and file failures
        system/descriptor.mojo       opening, status, reads and writes
        fs/file.mojo             whole-file operations
        fs/tree.mojo             directory operations and tree removal
    test/
        contract/missing.json   exact absent public signatures
        contract/uncovered.json declarations without a passing client
        contract/pending.json   unfinished installed clients and dependencies
        support/form.mjs
        support/run.mjs         native test runner
        support/modules.mjs     inventory and imports of every native module
        support/modules.mojo    calls in the combined native program
        platform/numbers.ts     installed numeric and text boundaries, with numbers.out
        platform/socket-lifetime.ts  listener release on drop, with socket-lifetime.out
        network/pressure.ts     installed half-close and listener checks
        network/pressure.mjs    Linux limits and TLS identities for the listener checks
        network/tls.ts          installed TLS half-close and context replacement
        network/http.ts         pipelining, deadlines, limits and failure isolation
        network/https.ts        handshake counts and agent policy separation
        native/<module>.mojo    native clients
        native/fsremove.mojo    isolated tree-removal test
        native/codecs.mojo      encoding vectors and split inputs
        native/check.mojo       shared test operations
        support/language.mjs    invokes the reference scope and client checks

## 5. Resources and errors

- The operation that acquires a temporary descriptor, directory stream or
  allocation releases it once on every exit. An operation returning a handle
  transfers that responsibility to its documented owner. Shared process
  streams stay open when a wrapper closes.
- System errors use `CODE: text` with the call and path where applicable.
  `strerrorname_np` gives the name for `errno`. Save errno before a conversion, allocation or cleanup.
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
The module map names the expected modules. Completion requires every signature
and every client with empty lists of unfinished operations and uses.

## 7. Tests

The [reference runner](https://github.com/tsoniclang/node-js/blob/main/docs/design.md#6-tests)
owns the clients, fixtures, output and Node controls. Select this package
through `TSONIC_PROVIDER` and `tsonic-mojo/test/support/client.mjs`
through `TSONIC_DRIVER`. Build and run each unchanged client with the
installed library. `test/contract/pending.json` records each pending client and
the missing module. Each client runs. Unknown or duplicate paths, a listed
pass and an unlisted failure all fail the check. Report pending clients
separately. `test/support/language.mjs` calls `test/contract/scope.mjs` and
`test/support/run.mjs` from node-js. Its providers and generated sources
stay in `contract/cases` and the reference support modules. Compare the
precise sorted missing signatures and uncovered declarations as specified
in the reference design. Only clients which pass all checks count.
Repeat the abort and terminal clients against the built executable.

Check both scopes against the same public inventory in both directions,
including every overload, field order, access, ownership, origins and
abilities. Compare path syntax, files, results and error codes with Node.
Native tests use the driver checkout’s runtime sources under the same
`tsonic_runtime` package name as installed clients.
The same runner builds one program from `test/support/modules.mjs` and
`test/support/modules.mojo`. Enumerate the Mojo files of that runtime and the
two provider source trees. Import each module including packages and
exercise an operation in each implementation. An empty package marker
only needs its import. A missing call for a new implementation fails
the test. Include system error text via both providers and the Mojo
standard library so that incompatible C declarations meet in one build.
Every module page justifies failure and thread rules. Verify them and
the lifetime of loans and handles with native and installed probes.
node-js `test/support/paths.mjs` supplies both generated path comparisons. The
installed runner exercises the real package without stand-ins. It runs
the provider's `test/platform/numbers.ts` and `test/platform/socket-lifetime.ts` plus generated supplementary
suffix cases with `--platform`. `test/support/language.mjs` also runs
`test/network/pressure.mjs` for the Linux [listener checks](net/net.md#proof)
and the installed [HTTP](net/http.md#native-rules-and-proof) and
[HTTPS](net/https.md#native-rules-and-proof) clients.
The two restricted processes use systemd's per-service descriptor and
address family limits. No settings change outside the test processes. No provider-only case contributes to
common declaration coverage or appears in the pending list.
Use bounded memory, swap, tasks, output and time for every build and run.
