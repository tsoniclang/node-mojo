# Implementation status

[Coverage](HLD.md#6-coverage) defines the requirements. The supported
build uses Linux x86-64, Mojo 1.3.0 and the Node 26.13.1 interface.

## Evidence

The signature check compares each public entry with the JavaScript
provider. The use check counts the declarations reached by common
clients that build and run against this package.
The runner rejects any missing or extra signature, any failed client
and any public declaration that no passing client reaches.

| Group | Checks |
| --- | --- |
| Paths | Compare POSIX and Windows path syntax, namespaced paths, rest inputs and glob matching with Node. |
| Process and OS | Compare system queries, interfaces, memory, credentials, process status, stdout and stderr. Native tests check cgroup limits, signal coalescing, saved errno and restoration of signal dispositions. Installed clients check stream subscriptions, nested warning listeners, unhandled failures and exit order. |
| Performance | Check mark order, detail copies, endpoint errors, observer lifetimes, elapsed and idle milliseconds, timer restart and sampled delay. |
| Utilities and console | Check argument parsing, text and array inspection, environment files, encodings, separate diagnostic streams, timers, counters and groups. |
| Files | Check synchronous and task operations, cursor and positioned I/O, concurrent close, directory traversal, links, copy and removal. Native removal uses a fresh tree under `.temp/` and verifies that an external link target survives. |
| URLs | Check shared parameter handles, parsing, domains, files, HTTP options, setters and legacy operations. |
| Crypto | Native tests check one-shot digests, random bytes and incremental HMAC. The shared clients exercise the remaining public operations. |
| Events and timers | Check cancellation, callback lifetime, handler shutdown, scheduling and copied identities. Run the native callback under address checking as well. |
| Streams | Check the 20 in-memory clients, including early close, canceled operations, transfer chains, final output and sink completion before EOF. The descriptor checks cover a slow pipe, a terminal, both pending directions and the last worker lease. |
| Buffers | Check byte operations, invalid input, base64 and text codecs including incremental decoding across split characters. |
| Network | Check all 16 net clients including local sockets, explicit binds, cancellation, reset, reactivation, late errors, mapped addresses and duplicate listeners. |
| TLS | Check all 15 TLS clients, two groups of ten failed handshakes, live context replacement, peer certificate fields against Node and a 50 MB final write after the peer sends its close alert. |
| HTTP and HTTPS | Check 27 common clients, the method and status tables, a pipelined pair, header and request deadlines, response failures, listener order, body ownership after handler return, HTTP/1.0 replies, bodyless responses with a declared length, upgrade bytes and reuse under changing credentials and TLS policy. |
| Terminal and lines | Check descriptor identity, prompts, split UTF-8, line endings, history, cursor editing, output errors and overlapping readers. Mojo cases exercise release of a pending question and an unused iterator. |
| Child processes | Ten installed clients exercise launch errors, pipes, environment, exit, close and signals. The native tests check descriptor counts, repeated status, signal delivery and the descriptor and EOF state of untouched output after exit. |
| Workers | Ten common clients cover identity, delivery before exit, transfers, termination, listeners, streams, peer close and the process boundary. Native checks split a frame at each byte, fill the socket and interrupt delivery. Installed checks cover unsupported V8 options, inherited channels and loss of the parent. |
| DNS | Check both imports, family, order, resolver options and service lookup. The loopback fixture checks mixed records, TTL, resolver cancellation and reuse. |
| HTTP/2 | Check 14 common clients with nghttp2 1.69 or later. Native checks cover invalid prefaces, the nghttp2 callback ABI and flow control in both directions. The shared tail client verifies progress on a second stream. |

The form check compares the shared files with the commits in
[form.json](../form.json), including the shared URL sources and pipe
writer. The native suite runs the individual checks and a combined
program importing the runtime and both providers by default. Installed
platform checks exercise numeric boundaries, UTF-8 path units, process
events and implicit server release.

## Provider checks

The [module map](design.md#2-module-map) lists the owners. The
[documented differences](differences.md) have provider checks. Native
file metadata distinguishes a missing entry from a path component
that is not a directory. A copy of a dangling link preserves the link.

## Listener release

Check listener release through common clients for timers, events, process,
child_process, worker_threads, fs watches, readline, net, TLS, dgram,
HTTP, HTTPS and HTTP/2. Exercise release after detach, one-shot dispatch,
a source's final event, self-detachment and failed dispatch. Mojo
ends remaining registrations with the loop. JavaScript makes no
guarantee for a listener still attached when the program exits.
