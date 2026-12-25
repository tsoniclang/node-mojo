# Implementation status

[Coverage and phases](HLD.md#6-coverage) defines the groups. The supported
build uses Linux x86-64, Mojo 1.3.0 and the Node 26.13.1 interface.

## Evidence

The reference inventory has 2,552 rows and 2,096 distinct public
declarations requiring a use. The provider supplies 510 complete
rows. The WriteStream header has no stream interfaces yet. In the
installed baseline, 70 of 259 shared clients run and match, reaching
367 declarations. Missing operations prevent 186 builds. Three other
clients report an incorrect error or range for a digest, permission mode
or signal. [Missing signatures](../test/contract/missing.json) and
[uncovered declarations](../test/contract/uncovered.json) are distinct.
Every operation in [pending clients](../test/pending.json) must produce
the exact listed diagnostic. Any other failure or unexpected pass fails.

| Group | Checks |
| --- | --- |
| Paths | Compare POSIX and Windows path syntax, namespaced paths, rest inputs and glob matching with Node. |
| Process and OS | Compare system queries, interfaces, memory, credentials, process status, stdout and stderr. The native client also checks cgroup limits and ancestors. |
| Files | Check synchronous and task operations, cursor and positioned I/O, concurrent close, directory traversal, links, copy and removal. Native removal uses a fresh tree under `.temp/` and verifies that an external link target survives. |
| URLs | Check shared parameter handles, parsing, domains, files, HTTP options, setters and legacy operations. |
| Crypto | The native client checks one-shot digests and random operations. |

The form check compares 25 files with the commits in
[form.json](../form.json), including the shared URL sources and pipe
writer. The native suite runs all four clients by default.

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
