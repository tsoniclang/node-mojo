# Low-level design of the installed Node library

## 1. Common form

[Part 16](https://github.com/tsoniclang/tsonic/blob/main/spec/current/lld/16-our-libraries.md)
fixes how a program uses this library.
[Differences of the targets](differences.md) describes numeric and text behavior. The
[common design](https://github.com/tsoniclang/node-js/blob/main/docs/design.md)
owns the complete signatures, options, status codes, timing of failures
and controls. A module page here specifies how to implement that contract
in Tsonic and Mojo. The [state](state.md) records outstanding work.

## 2. Module map

Each row owns the public source file of the same name in `src` and
its private folder. A subpath names a file in the same folder.
Keep the layer order in the [HLD](HLD.md#3-layers-and-dependencies).
A public file which declares native operations has a sibling `.rules.json`
and a `.mojo` module. If it has a native folder, `__init__.mojo` in that
folder owns the module. Each native package requires this initializer.

| Layer | File and subpaths | Responsibility |
| --- | --- | --- |
| Values | [path](host/path.md), posix, win32 | Lexical path operations |
| Values | [os](host/os.md) | Host queries and constants |
| Values | [assert](host/assert.md), strict | Assertions and failure checks |
| Values | [buffer](io/buffer.md) | Bytes and encodings |
| Values | [string_decoder](io/string_decoder.md) | Incomplete character sequences |
| Values | [dns](net/dns.md), promises | Queries and DNS records |
| Delivery | [events](io/events.md) | Listener ownership and waits |
| Delivery | [timers](io/timers.md), promises | Scheduled calls and ticks |
| Delivery | [stream](io/stream.md), consumers, promises | Byte streams and transforms |
| Services | [fs](io/fs.md), promises | Files, watches and descriptors |
| Services | [process](host/process.md) | Program resources and standard streams |
| Services | [child_process](host/child_process.md) | Child, pipes and end status |
| Services | [worker_threads](host/worker_threads.md) | Worker lifetime and messages |
| Services | [tty](io/tty.md) | Terminals and terminal modes |
| Services | [readline](io/readline.md), promises | Line input and editing |
| Services | [util](host/util.md) | Text, options and inspection |
| Services | [console](host/console.md) | Lines, groups, counters and timings |
| Services | [perf_hooks](host/perf_hooks.md) | Monotonic observations |
| Services | [crypto](host/crypto.md) | OpenSSL operations |
| Services | [zlib](io/zlib.md) | Filters and compression |
| Services | [url](host/url.md) | URLs and parameter entries |
| Services | [querystring](host/querystring.md) | Legacy query syntax |
| Network | [net](net/net.md) | Connections and listeners |
| Network | [dgram](net/dgram.md) | Datagrams |
| Network | [tls](net/tls.md) | Secure connections |
| Network | [http](net/http.md) | Requests and HTTP/1 servers |
| Network | [https](net/https.md) | HTTP with TLS |
| Network | [http2](net/http2.md) | HTTP/2 sessions |

## 3. Native rules

Take portable Tsonic bodies unchanged through [the pinned form](HLD.md#2-shared-files).
A native boundary translates only its platform operations. Keep state
with its resource. Thread-local native state is a Defaultable value
supplied by the loop. Share mutable handles only on that loop. Work on
the pool owns all input and output. A source passing a callback to
native code transfers ownership. It never supplies a borrowed closure.

Use [the loop](io/tasks.md) for all waits. The native signature
receives primitive values, text and native handles. Only a retained
`() => void` timer needs to cross into native code. A timer has a
`Handler` implementing a callback trait derived from `Callback`.
Invoke it outside any loan of a loop slot, then end it once on its
loop, including cancellation, self-cancellation and failure. Cancel
detaches immediately. Its end runs at the next turn or at program exit.
Listeners taking values and callbacks giving tasks run in Tsonic.

## 4. Operations and failures

Preserve the common distinction between an immediate operation and a
task. Supply validation, host and loader errors inside a task if that
operation returns one. Keep the structured error code before the
platform detail. A retained callback ends after its last use or when
its registration is removed. If it is running, defer release until it
returns, also when it throws. An error of release follows the callback
error path. The loop ends outstanding registrations at program exit.

## 5. Native dependencies

Linux x86-64 supplies glibc (tested with 2.43). In addition to the
[platform details](HLD.md#linux-only), descriptor readiness, inotify,
pidfds, signalfd, socket flags, termios, ioctl and native record layouts
are Linux only. Each owning page states where they are used. Load optional
libraries locally at first use through glibc dlopen using the stated
soname, RTLD_NOW and RTLD_NODELETE. Resolve symbols from the matching
handle and report a missing dependency by library or symbol name.
An operation which cannot fail uses stored results or direct host
primitives, never a fallible lazy load.

| Service | SONAME | Tested version |
| --- | --- | --- |
| Digests and TLS | libcrypto.so.3, libssl.so.3 | 3.5.5 |
| Raw DNS | libcares.so.2 | 1.34.6 |
| HTTP/2 | libnghttp2.so.14 | 1.68.0 |
| Compression | libz.so.1 | 1.3.1 |
| Brotli | libbrotlienc.so.1, libbrotlidec.so.1, libbrotlicommon.so.1 | 1.2.0 |
| Zstandard | libzstd.so.1 | 1.5.7 |
| Domain names and text | libicuuc.so.78 through .74 | 78.2 |

The root `recipe.yaml` declares the native packages and their version
ranges for the conda package. It reads the package name, version, files
and license from `package.json`. The installed library consists of the
source tree, native files and `tsonic.json` under
`share/tsonic/node-mojo`. The release check in `tsonic-mojo` installs
both providers with pixi and compiles one program that uses both.

## 6. Tests

Keep all public clients and their expected results with node-js.
The [runner](HLD.md#7-tests) compares this provider's exports and
members against the common scope and applies the same checks to an
installed executable. The compiler counts the unique declarations used
by successful clients, resolving aliases, fields, overloads and releases
against the common reference. A missing class interface clause counts
as an incomplete heading. The signature inventory and use inventory
are independent. Native checks do not count as declaration uses.

`test/native/callback.mojo` exercises the C callback ABI of c-ares
and nghttp2 under optimization and AddressSanitizer. Check each shared file at its exact source commit. Measure
common operations against handwritten Mojo using the same inputs,
compiler options and host.
