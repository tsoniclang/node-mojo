# node:dns

The [common contract](https://github.com/tsoniclang/node-js/blob/main/docs/net/dns.md)
defines the two entry points, records, failure timing and omissions.

## System lookup

Pin the public overloads, resolver, order check and record classes from
node-js. The provider in `platform.ts` selects the system resolver or a
raw DNS query. For address and reverse service lookup use the existing
[shared address layer](https://github.com/tsoniclang/globals-mojo/blob/main/docs/network/socket.md).
A literal of the requested family needs no worker. Other inputs, and the service of an
address and port, use the loop's worker pool. Pass through family, flags,
port and order. Validate the three hint bits once. The shared address layer maps them to the host flags. Sort by
family stably when an explicit or default order requires it. System
lookup is independent of the servers of a raw resolver.

## Raw queries

The native default state holds the result order and a resolver for
the module operations. Each `Resolver` owns separate options. Store
timeout, tries, server addresses and local binds. A change affects
future queries on that resolver alone. Load the native library named by `system/libraries.CARES` from c-ares
1.34 or later when its service is needed. Constructing an ordinary
resolver only stores settings. Configuration errors and missing symbols
report the corresponding operation. A query reports failure at await.

Each server entry must name a single numeric IP address, optionally
with a port. Bracket IPv6 addresses when specifying a port. Validate
all entries before passing the list to c-ares. A rejected update keeps
the previous server list.

Give each live query its own channel. c-ares cancels a whole channel,
so sharing across tasks would cancel unrelated queries on release of
one task. Apply the timeout and retry count when opening each channel.
Install local binds and servers before submitting the query. The
socket-state callback of `ares_init_options` tracks
every read and write interest. Use `ares_timeout` for the next deadline.
The loop already owns descriptor readiness, timeouts and signals.
`wait.ts` awaits the first ready descriptor, timer or cancellation,
drops the other waits, then calls c-ares. Only after detachment may a
descriptor close or return to c-ares. There is no service thread.
`cancel()` marks and wakes current queries of this resolver. A new
query starts unaffected. Cancellation and a normal answer each settle
a task at most once. On release the channel ends before its callback
context. Never call a program handler from c-ares.

## Records and native boundary

`channel.mojo` owns the C channel, its configuration and the
nonraising callbacks. The answer callback retains one copy of the c-ares
answer for access after return. `native.mojo` binds these operations to
the loop and calls the C record accessors. `answers.ts` selects the record
classes and copies the requested fields. Keep answer order, optional
fields, repeated text chunks, TTL and byte arrays. Use the c-ares record
accessors for A, AAAA, CAA, CNAME, MX, NAPTR, NS, PTR, SOA, SRV, TLSA and
TXT. Unrepresented records have no public variant. The error mapping
uses the numeric c-ares status. Stored result order, cancellation flags,
socket interests and signal registrations require no host calls that
can fail. Operations that load a library, query the system or read
external data can fail. The resolver and every callback context are
local to their program loop.

## Checks

The Mojo callback test on both hosts passes a context through
`ares_gethostbyname` for a literal loopback address under -O3 and
-O1 with AddressSanitizer. Four installed clients cover both exports,
system lookup, order, invalid input, record values, a local DNS server
with mixed answers, cancellation and subsequent reuse. The Node
reference checks the server before the same case on each target.

### Files of dns

- `src/dns.ts`, `src/dns/promises.ts`, `src/dns/records.ts` are pinned from node-js.
- `src/dns/platform.ts`, `src/dns/answers.ts`, `src/dns/wait.ts`
- `src/dns/native.ts`, `src/dns/native.rules.json`, `src/dns/native.mojo`
- `src/dns/__init__.mojo`, `src/dns/channel.mojo`
