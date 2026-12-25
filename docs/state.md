# Implementation status

[Coverage and phases](HLD.md#6-coverage) defines the groups. The supported
build uses Linux x86-64, Mojo 1.3.0 and the Node 26.13.1 interface.

## Evidence

The installed package exposes 511 checked exports and members. The
reference suite builds 168 shared clients. Of these, 67 run and match
their controls. The [pending list](../test/pending.json) identifies
the missing dependencies and exact diagnostics of the other 101 clients.
Any other failure or an unexpected pass fails the run.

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

Phase B provides shared streams and events, including the dependent
console, process streams and subscriptions, file streams and watchers.
It also supplies the remaining crypto operations, timers, networking
and the other modules listed in the [coverage table](HLD.md#6-coverage).
A pending client records unfinished work. No public operation has a
confirmed permanent platform exclusion.
