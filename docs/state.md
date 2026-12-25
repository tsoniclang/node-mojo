# Implementation status

[Coverage and phases](HLD.md#6-coverage) defines the groups. The supported
build uses Linux x86-64, Mojo 1.3.0 and the Node 26.13.1 interface.

## Evidence

The reference inventory has 2,554 rows and 2,098 distinct public
declarations requiring a use. The provider supplies 1,315 complete
rows. The WriteStream header has no stream interfaces yet. Of 271
installed common clients, 171 match, reaching 1,142 declarations. The
remaining 100 require operations the provider does not supply yet.
[Missing signatures](../test/contract/missing.json) and
[uncovered declarations](../test/contract/uncovered.json) are distinct.
Every operation in [pending clients](../test/contract/pending.json) must produce
the exact listed diagnostic. Any other failure or unexpected pass fails.

| Group | Checks |
| --- | --- |
| Paths | Compare POSIX and Windows path syntax, namespaced paths, rest inputs and glob matching with Node. |
| Process and OS | Compare system queries, interfaces, memory, credentials, process status, stdout and stderr. The native client also checks cgroup limits and ancestors. |
| Files | Check synchronous and task operations, cursor and positioned I/O, concurrent close, directory traversal, links, copy and removal. Native removal uses a fresh tree under `.temp/` and verifies that an external link target survives. |
| URLs | Check shared parameter handles, parsing, domains, files, HTTP options, setters and legacy operations. |
| Crypto | The native client checks one-shot digests and random operations. |
| Events and timers | Check cancellation, callback lifetime, handler shutdown, scheduling and copied identities. Run the native callback under address checking as well. |
| Streams | Check the 20 in-memory clients, including early close, canceled operations, transfer chains, final output and sink completion before EOF. The descriptor checks cover a slow pipe, a terminal, both pending directions and the last worker lease. |
| Buffers | Check byte operations, invalid input, base64 and text codecs including incremental decoding across split characters. |
| Network | Check all 15 net clients including local sockets, explicit binds, cancellation, reset, reactivation, late errors, mapped addresses and duplicate listeners. |
| TLS | Check all 15 TLS clients, two groups of ten failed handshakes, live context replacement, peer certificate fields against Node and a 50 MB final write after the peer sends its close alert. |
| HTTP and HTTPS | Check 26 common clients, the method and status tables, a pipelined pair, header and request deadlines, response failures, listener order, body ownership after handler return, HTTP/1.0 replies, bodyless responses with a declared length, upgrade bytes and reuse under changing credentials and TLS policy. |

The form check compares the shared files with the commits in
[form.json](../form.json), including the shared URL sources and pipe
writer. The native suite runs the seven clients and a combined program
importing the runtime and both providers by default. Four installed platform checks exercise numeric
boundaries, UTF-8 path units and implicit server release.

## Remaining groups

Complete the groups in [the module map](design.md#2-module-map).
[Differences of the targets](differences.md) identifies checks which
belong with the native provider. No permanent exclusion is approved.

## Listener release

Shared client checks remain for timers, events/transport, process,
child_process, worker_threads, fs watches, readline, net, TLS, dgram,
HTTP, HTTPS and HTTP/2. Exercise release after detach, one-shot dispatch,
a source's final event, self-detachment and failed dispatch. Mojo
ends remaining registrations with the loop. JavaScript makes no
guarantee for a listener still attached when the program exits.
