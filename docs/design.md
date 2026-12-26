# Low-level design of the installed Node library

## 1. Common form

[Part 16](https://github.com/tsoniclang/tsonic/blob/main/spec/current/lld/16-our-libraries.md)
fixes how a program uses this library.
[Differences of the targets](differences.md) describes numeric and text behavior. The
[common design](https://github.com/tsoniclang/node-js/blob/main/docs/design.md)
owns the complete signatures, options, status codes, timing of failures
and controls. A module page here specifies how to implement that contract
in Tsonic and Mojo. The [state](state.md) records verification requirements.

## 2. Module map

Keep the layer order in the [HLD](HLD.md#3-layers-and-dependencies).
A file declaring native operations has a sibling `.rules.json` and a
`.mojo` implementation or a native folder with `__init__.mojo`.

Each row names one module, its allowed imports, public entry points,
file inventory and primary tests. Shared checks use the installed
clients under `contract/cases` in node-js. A module with a native
folder implements its declarations in the folder's `__init__.mojo`.

| Layer | Module | Owns | May import | Folders | Public entries | Part | Tests |
| --- | --- | --- | --- | --- | --- | --- | --- |
| values | package | Compilation target and ABI check | — | `src` | — | `docs/design.md` | `test/support` |
| values | text | Shared bytes, C strings, encoding, ordering and UTC clock | — | `src/text` | — | `docs/design.md` | `test/native` |
| values | intl | Lazy ICU symbol lookup | system | `src/intl` | — | `docs/design.md` | `test/native` |
| values | system | Library names, OpenSSL loader, descriptors, signals and errors | text | `src/system` | — | `docs/design.md` | `test/native` |
| values | assert | Assertions and failure checks | — | `src`, `src/assert` | `src/assert/strict.ts`, `src/assert.ts` | `docs/host/assert.md` | `contract/cases/assert` |
| values | path | Lexical path operations | system | `src`, `src/path` | `src/path/posix.ts`, `src/path/win32.ts`, `src/path.ts` | `docs/host/path.md` | `contract/cases/path` |
| values | os | Host queries and constants | system, text | `src`, `src/os` | `src/os.ts` | `docs/host/os.md` | `contract/cases/os` |
| values | buffer | Bytes and encodings | text | `src`, `src/buffer` | `src/buffer.ts` | `docs/io/buffer.md` | `contract/cases/buffer` |
| values | string_decoder | Incomplete character sequences | buffer, text | `src` | `src/string_decoder.ts` | `docs/io/string_decoder.md` | `contract/cases/string_decoder` |
| delivery | timers | Scheduled calls and ticks | — | `src`, `src/timers` | `src/timers/promises.ts`, `src/timers.ts` | `docs/io/timers.md` | `contract/cases/timers` |
| delivery | events | Listener ownership and waits | system, timers | `src`, `src/events` | `src/events.ts` | `docs/io/events.md` | `contract/cases/events` |
| delivery | streams | Shared wait queue and compression codecs | events, system | `src/streams` | — | `docs/design.md` | `test/network` |
| delivery | stream | Byte streams and transforms | events, string_decoder, system | `src`, `src/stream`, `src/stream/transform` | `src/stream/consumers.ts`, `src/stream/promises.ts`, `src/stream.ts` | `docs/io/stream.md` | `contract/cases/stream` |
| services | zlib | Compression, decompression and CRC-32 | events, stream, streams, system, text | `src`, `src/zlib` | `src/zlib.ts` | `docs/io/zlib.md` | `contract/cases/zlib` |
| services | fs | Files, watches and descriptors | buffer, events, path, stream, string_decoder, system, text, timers | `src`, `src/fs` | `src/fs/promises.ts`, `src/fs.ts` | `docs/io/fs.md` | `contract/cases/fs` |
| services | process | Program resources and standard streams | events, fs, os, stream, string_decoder, system, text | `src`, `src/process` | `src/process.ts` | `docs/host/process.md` | `contract/cases/process` |
| services | child_process | Launch, signals, pipes and exit | events, os, process, stream, streams, string_decoder, system, text, timers | `src`, `src/child_process` | `src/child_process.ts` | `docs/host/child_process.md` | `contract/cases/child_process` |
| services | worker_threads | Worker launch and message ports | child_process, events, process, stream, streams, system, text, timers | `src`, `src/worker_threads` | `src/worker_threads.ts` | `docs/host/worker_threads.md` | `contract/cases/worker_threads` |
| services | tty | Terminal identity and process streams | process | `src` | `src/tty.ts` | `docs/io/tty.md` | `contract/cases/tty` |
| services | readline | Line input, editing and output | events, stream, string_decoder, text, timers | `src`, `src/readline` | `src/readline.ts`, `src/readline/promises.ts` | `docs/io/readline.md` | `contract/cases/readline` |
| services | util | Arguments, formatting and text decoding | intl, text | `src`, `src/util` | `src/util.ts` | `docs/host/util.md` | `contract/cases/util` |
| services | perf_hooks | Marks, measurements, observers and loop samples | system, timers | `src`, `src/perf_hooks`, `src/performance` | `src/perf_hooks.ts` | `docs/host/perf_hooks.md` | `contract/cases/perf_hooks` |
| services | console | Lines, groups, counters and timings | process, stream, util | `src`, `src/console` | `src/console.ts` | `docs/host/console.md` | `contract/cases/console` |
| services | crypto | OpenSSL operations | buffer, string_decoder, system, text | `src`, `src/crypto` | `src/crypto.ts` | `docs/host/crypto.md` | `contract/cases/crypto` |
| services | url | URLs and parameter entries | intl, path, text | `src`, `src/url` | `src/url.ts` | `docs/host/url.md` | `contract/cases/url` |
| services | querystring | Legacy query syntax | url | `src`, `src/querystring` | `src/querystring.ts` | `docs/host/querystring.md` | `contract/cases/querystring` |
| network | network | Shared TCP, UDP, TLS and HTTP transport | events, streams, system, text | `src/network` | — | `docs/design.md` | `test/network` |
| network | net | Connections and listeners | events, network, stream, streams, string_decoder, timers | `src`, `src/net` | `src/net.ts` | `docs/net/net.md` | `contract/cases/net` |
| network | dns | System lookup and DNS queries | events, network, system, text | `src`, `src/dns` | `src/dns.ts`, `src/dns/promises.ts` | `docs/net/dns.md` | `contract/cases/dns` |
| network | dgram | UDP packets and listeners | buffer, events, net, network | `src`, `src/dgram` | `src/dgram.ts` | `docs/net/dgram.md` | `contract/cases/dgram` |
| network | tls | Secure connections | events, net, network, stream, system, text | `src`, `src/tls` | `src/tls.ts` | `docs/net/tls.md` | `contract/cases/tls` |
| network | http | Requests and HTTP/1 servers | events, net, network, stream, streams, string_decoder, text, timers, tls, url | `src`, `src/http` | `src/http.ts` | `docs/net/http.md` | `contract/cases/http` |
| network | https | HTTP with TLS | crypto, events, http, net, network, stream, tls | `src`, `src/https` | `src/https.ts` | `docs/net/https.md` | `contract/cases/https` |
| network | http2 | HTTP/2 sessions and streams | events, http, net, network, stream, streams, string_decoder, system, timers, tls, url | `src`, `src/http2` | `src/http2.ts` | `docs/net/http2.md` | `contract/cases/http2` |
| tests | form | Copy from pinned source | — | `scripts` | — | `docs/design.md` | `test/support` |
| tests | platform | Installed platform checks | — | `test/platform` | — | `docs/design.md` | `test/platform` |
| tests | peers | Listener, TLS and HTTP checks | — | `test/network` | — | `docs/design.md` | `test/network` |
| tests | native | Native controls | — | `test/native` | — | `docs/design.md` | `test/native` |
| tests | support | Checks, programs and runners | form | `test/support` | — | `docs/design.md` | `test/support` |
| tests | cost | Paired measurements | — | `test/cost` | — | `docs/design.md` | `test/cost` |

### Structure check

Use the same `test/contract/structure.mjs` that checks the reference
provider, passing the absolute installed provider root. The checker
reads this map and each listed part, checks declarations against
`tsonic.json` and reads each Tsonic, JavaScript and native import.
Reject cycles, imports of a higher layer, unlisted dependencies and
missing, repeated or obsolete paths. Enforce the [size and folder
rules](HLD.md#4-directories) on implementation and tests. Place three
related files with a common first word in a subject folder.
Mojo requires `__init__.mojo` in each package, so this file does not count as a unit. Public names with fixed
input order and callbacks with a prescribed C signature are listed
below. An unused exception fails.

### Fixed inputs

| File | Function | Inputs | Reason |
| --- | --- | ---: | --- |
| `src/child_process.ts` | `SpawnSyncResult.constructor` | 6 | The common spawn result takes all six public output fields. |
| `src/dns/records.ts` | `NaptrRecord.constructor` | 6 | The public constructor takes the six NAPTR fields. |
| `src/dns/records.ts` | `SoaRecord.constructor` | 7 | The public constructor takes the seven SOA fields. |
| `src/dns/records.ts` | `AnyNaptrRecord.constructor` | 6 | The tagged NAPTR result has the same six public inputs. |
| `src/dns/records.ts` | `AnySoaRecord.constructor` | 7 | The tagged SOA result has the same seven public inputs. |
| `src/fs/stats.ts` | `Dirent.constructor` | 9 | The public entry takes both names and seven kind flags. |
| `src/fs/stats.ts` | `StatFs.constructor` | 7 | The public snapshot requires seven file system counters. |
| `src/os/values.ts` | `CpuInfo.constructor` | 7 | The public processor record requires the model, speed and five times. |
| `src/os/values.ts` | `NetworkAddress.constructor` | 6 | The public address record requires all six network fields. |
| `src/process/values.ts` | `ResourceUsage.constructor` | 16 | The public snapshot preserves the order of all resource counters. |
| `src/tls/options.ts` | `PeerCertificate.constructor` | 6 | The public certificate snapshot takes six fields. |
| `src/url/parts.ts` | `LegacyUrl.constructor` | 12 | The public legacy parser result exposes all twelve components in order. |
| `src/fs/fsevents.mojo` | `_receive` | 6 | FSEventStreamCallback takes the stream, context, count, paths, flags and event identifiers. |
| `src/network/selection.mojo` | `_choose` | 6 | The OpenSSL protocol selection callback fixes all six inputs. |
| `src/http2/frames.mojo` | `_header` | 8 | nghttp2 passes two byte ranges, the frame, flags, session and context. |
| `src/http2/frames.mojo` | `_data` | 6 | nghttp2 supplies the stream, flags, byte range, session and context. |
| `src/http2/frames.mojo` | `_read` | 7 | The nghttp2 data provider fills a destination and returns flags. |

## 3. Native rules

Take portable Tsonic bodies unchanged through [the pinned form](HLD.md#2-shared-files).
A native boundary translates only its platform operations. Keep state
with its resource. Thread-local native state is a Defaultable value
supplied by the loop. Share mutable handles only on that loop. Work on
the pool owns all input and output. A source passing a callback to
native code transfers ownership. It never supplies a borrowed closure.

Use [the loop](io/tasks.md) for all waits. The native signature
receives values including scalars, text, lists, spans, native handles and callbacks. A retained
timer takes `() => void`. A process registration takes one typed
notification callback, with scalar and text inputs. A timer has a
`Handler` that owns a callback implementing `Tick`, a trait derived from `Callback`.
Invoke it outside any loan of a loop slot, then end it once on its
loop, including cancellation, self-cancellation and failure. Cancel
detaches immediately. Its end runs at the next turn or at program exit.
Tsonic adapts notifications to the public listener types. Callbacks
giving tasks run in Tsonic. The native event owner uses the loop's
`Called` for retained synchronous functions.

## 4. Operations and failures

Preserve the common distinction between an immediate operation and a
task. Supply validation, host and loader errors inside a task if that
operation returns one. Keep the structured error code before the
platform detail. A retained callback ends after its last use or when
its registration is removed. If it is running, defer release until it
returns, also when it throws. An error of release follows the callback
error path. The loop ends outstanding registrations at program exit.

The system descriptor module owns the two native `stat` layouts. Both use eighteen 64-bit words. Read device identity, inode, mode and size using the host layout. The access and modification times are adjacent pairs of words. The same module owns open flags, nonblocking mode, close-on-exec and duplication. Preserve existing status flags when enabling nonblocking mode. Reexport error codes from the shared `system/errno` table.

Descriptor writes, stream readiness checks, synchronous child transfers and the
initial worker message all use `Poll` and `poll` from the copy of
`system/write.mojo`. That module owns the host-specific count width for
the entire program. Each caller keeps the records until the call returns
and handles the ready events or the system error.

## 5. Native dependencies

The [operating system boundary](HLD.md#operating-systems) uses glibc
on Linux x86-64 and libSystem on macOS arm64. Each native owner
selects its implementation from the compilation target. The [shared
library table](https://github.com/tsoniclang/globals-mojo/blob/main/src/system/libraries.mojo)
provides every filename at the pinned revision. Use the same names
for diagnostics. Load optional libraries locally at first use with
RTLD_NOW and RTLD_NODELETE. Resolve symbols from the matching
handle and report a missing dependency by library or symbol name.
An operation which cannot fail uses stored results or direct host
primitives, never a fallible lazy load.

| Service | Linux | macOS | Tested on Linux |
| --- | --- | --- | --- |
| Digests and TLS | libcrypto.so.3, libssl.so.3 | libcrypto.3.dylib, libssl.3.dylib | 3.5.5 |
| Raw DNS | libcares.so.2 | libcares.2.dylib | 1.34.6 |
| HTTP/2 | libnghttp2.so.14 | libnghttp2.14.dylib | 1.72.0 |
| Compression | libz.so.1 | libz.1.dylib | 1.3.1 |
| Brotli | libbrotlienc.so.1, libbrotlidec.so.1 | libbrotlienc.1.dylib, libbrotlidec.1.dylib | 1.2.0 |
| Zstandard | libzstd.so.1 | libzstd.1.dylib | 1.5.7 |
| Domain names and text | libicuuc.so.N | libicuuc.N.dylib | 78.2 |

Try ICU majors from 99 down to 74. The symbol suffix must agree
with the major of the loaded library.

The root `pixi.toml` declares the required native packages and their
version ranges. The npm archive of `@tsonic/node-mojo` includes this
file, `tsonic.json` and the sources. The Mojo command checks the project's
Pixi environment and links the installed sources under `node_modules`.
The release check installs both providers with npm and compiles one
program that uses both.

## 6. Tests

### Paired measurements

Run the [paired measurements](https://github.com/tsoniclang/node-js/blob/main/docs/design.md#paired-measurements)
on one core. Require identical results before comparing times. Keep
measurements separate from declaration coverage and ordinary tests.

The shared Node and HTTP clients live in node-js. The handwritten
Mojo code uses standard library strings and lists, libc files and
directories, libcurl for the HTTPS URL, OpenSSL for SHA-256 and HMAC,
zlib for gzip and libevent for HTTP. These comparison dependencies
are confined to tests. Both builds use the same optimization level.
A listener list dispatches two callbacks and counts the deliveries.
The independent directory walk selects the native dirent layout at
compile time. Read the kind and name at offsets 18 and 19 on Linux
x86-64, 20 and 21 on macOS arm64.

The Mojo `stream` pair has a limit of 1.50. Each regular file read
and write runs on the worker pool. The caller awaits completion and
each job holds its descriptor lease until the system call ends.
The handwritten client calls `fread` and `fwrite` synchronously on one
thread. Both transfer 64 KiB at a time and verify the complete file.

The Mojo `intl` pair has a limit of 1.50. The handwritten decimal
formatter calls the fixed ICU 78 entry point and accepts ASCII only.
The library selects the installed ICU version and builds the formatter
from locale and number settings before timing. Each timed call resolves
the versioned functions, formats with that configuration and handles
arbitrary scripts and lengths. Short ASCII results use the same ICU
formatter and skip the general UTF-16 conversion.

The Mojo `url` pair has a limit of 1.50. The handwritten control passes
one absolute HTTPS URL to libcurl and requests two strings. The library
applies URL Standard input cleaning, host checks, path normalization
and percent encoding. It keeps the complete mutable URL, including
query and fragment, for subsequent setters and live parameter access.

### Contract checks

Keep all public clients and their expected results with node-js.
The [runner](HLD.md#7-tests) compares this provider's exports and
members against the common scope and runs the clients with the installed
library. The compiler counts the unique declarations used
by successful clients, resolving aliases, fields, overloads and releases
against the common reference. A missing class interface clause counts
as an incomplete heading. The signature inventory and use inventory
are independent. Native checks do not count as declaration uses.

The platform suite drops outstanding key generation and derivation tasks.
`test/support/lifetimes.mjs` installs the private Wake source, its native module
and its rules in a test program. A second waiter must fail without disturbing
the first. The same program releases a read on redirected standard input,
resumes it, appends to redirected standard output and leaves the rest for cat.
Check the combined bytes and the original output prefix.

`test/native/callback.mojo` exercises the C callback ABI of c-ares
and nghttp2 under optimization and AddressSanitizer. Check each shared file at its exact source commit. Measure
common operations against handwritten Mojo using the same inputs,
compiler options and host.

### Files of package

- `src/__init__.mojo`

### Files of text

- `src/text/__init__.mojo`
- `src/text/base64.mojo`
- `src/text/bytes.mojo`
- `src/text/clock.mojo`
- `src/text/codecs.ts`
- `src/text/cstring.mojo`
- `src/text/hex.ts`
- `src/text/join.mojo`
- `src/text/join.rules.json`
- `src/text/join.ts`
- `src/text/label.ts`
- `src/text/order.ts`
- `src/text/singlebyte.ts`
- `src/text/utf16.ts`
- `src/text/utf8.ts`

### Files of intl

- `src/intl/__init__.mojo`
- `src/intl/icu.mojo`
- `src/intl/icu.rules.json`
- `src/intl/icu.ts`

### Files of system

- `src/system/__init__.mojo`
- `src/system/worker.mojo`
- `src/system/parent_linux.mojo`
- `src/system/parent_macos.mojo`
- `src/system/context.mojo`
- `src/system/context.rules.json`
- `src/system/context.ts`
- `src/system/clock.mojo`
- `src/system/descriptor.mojo`
- `src/system/errno.mojo`
- `src/system/errors.mojo`
- `src/system/host.mojo`
- `src/system/host.rules.json`
- `src/system/host.ts`
- `src/system/libraries.mojo`
- `src/system/linux.mojo`
- `src/system/macos.mojo`
- `src/system/signals.mojo`
- `src/system/openssl.mojo`
- `src/system/os_darwin.mojo`
- `src/system/os_linux.mojo`
- `src/system/write.mojo`

### Files of streams

- `src/streams/__init__.mojo`
- `src/streams/brotli.mojo`
- `src/streams/compression.mojo`
- `src/streams/input.mojo`
- `src/streams/wait.ts`

### Files of network

- `src/network/__init__.mojo`
- `src/network/address.mojo`
- `src/network/address.rules.json`
- `src/network/address.ts`
- `src/network/connection.ts`
- `src/network/context.mojo`
- `src/network/context.rules.json`
- `src/network/context.ts`
- `src/network/framing.mojo`
- `src/network/framing.rules.json`
- `src/network/framing.ts`
- `src/network/headers.ts`
- `src/network/pool.mojo`
- `src/network/pool.rules.json`
- `src/network/pool.ts`
- `src/network/selection.mojo`
- `src/network/socket.mojo`
- `src/network/socket.rules.json`
- `src/network/socket.ts`
- `src/network/tls.mojo`
- `src/network/tls.rules.json`
- `src/network/tls.ts`
- `src/network/token.ts`
- `src/network/turns.ts`
- `src/network/write.ts`

### Files of form

- `scripts/take-form.mjs`

### Files of platform

- `test/platform/emitter-release.ts`, `test/platform/emitter-release.out`
- `test/platform/handle-release.ts`, `test/platform/handle-release.out`
- `test/platform/socket-release.ts`, `test/platform/socket-release.out`
- `test/platform/response-release.ts`, `test/platform/response-release.out`
- `test/platform/handshake-release.ts`, `test/platform/handshake-release.out`
- `test/platform/stream-release.ts`, `test/platform/stream-release.out`
- `test/platform/writer-release.ts`, `test/platform/writer-release.out`
- `test/platform/fs.ts`, `test/platform/fs.out`
- `test/platform/http2.ts`, `test/platform/http2.out`
- `test/platform/crypto-release.ts`, `test/platform/crypto-release.out`
- `test/platform/worker-limits.ts`, `test/platform/worker-limits.out`
- `test/platform/numbers.out`
- `test/platform/numbers.ts`
- `test/platform/process-events.out`
- `test/platform/process-events.ts`
- `test/platform/monitor.out`
- `test/platform/monitor.ts`
- `test/platform/readline-cancel.out`
- `test/platform/readline-cancel.ts`
- `test/platform/readline-restart.out`
- `test/platform/readline-restart.ts`
- `test/platform/socket-lifetime.out`
- `test/platform/socket-lifetime.ts`
- `test/platform/timer-release.out`
- `test/platform/timer-release.ts`

### Files of peers

- `test/network/http.ts`
- `test/network/https.ts`
- `test/network/measure.mjs`
- `test/network/measure.ts`
- `test/network/pressure.mjs`
- `test/network/pressure.ts`
- `test/network/tls.ts`

### Native controls

Each native test builds against the selected tsonic-mojo runtime.
On macOS the runtime's Darwin supervisor limits each command and its
descendants to 6 GiB and 300 seconds for a build or 45 seconds for
a run. Use two compilation threads per build. Follow the
[Mac concurrency limits](https://github.com/tsoniclang/tsonic-mojo/blob/main/docs/design/lld/08-tests.md#7-limits-of-a-run)
across all runners. Linux uses the existing systemd scope and timeout.

Print the host, program and mode for each native control. Run the optimized
programs on both hosts. Use ThreadSanitizer on the stream control and
AddressSanitizer on the Linux callback and stream controls. Only Linux
runs the full address checks for invalid reads and writes. Apple’s
AddressSanitizer runtime does not match Mojo’s upstream LLVM runtime.

On macOS also run the optimized callback, stream, process, fs and fsremove
controls under the shared supervisor with `--leaks`, 150 seconds and 6 GiB.
The socket control in globals-mojo uses the same leak check. This detects
unreachable allocations at exit. Scribbling freed allocations and recording
allocation stacks help diagnose failures. These modes cannot certify the
absence of invalid reads or writes.

### Files of native

- `test/native/callback.mojo`
- `test/native/check.mojo`
- `test/native/children.mojo`
- `test/native/frames.mojo`
- `test/native/codecs.mojo`
- `test/native/crypto.mojo`
- `test/native/fs.mojo`
- `test/native/fsremove.mojo`
- `test/native/process.mojo`
- `test/native/stream.mojo`
- `test/native/zlib.mojo`

### Files of support

- `test/support/form.mjs`
- `test/support/language.mjs`
- `test/support/lifetimes.mjs`
- `test/support/modules.mjs`
- `test/support/modules.mojo`
- `test/support/run.mjs`

### Files of cost

- `test/cost/node.mojo`
- `test/cost/files.mojo`
- `test/cost/http.mojo`
