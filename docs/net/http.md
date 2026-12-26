# node:http

The [common http contract](https://github.com/tsoniclang/node-js/blob/main/docs/net/http.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/http` of node-js.

## Messages and agents

`src/http.ts` exports request, get and createServer from `src/http/{client,server}.ts`.
`src/http/headers.ts` and `src/http/options.ts` come from node-js. The private `src/network/token.ts`
is the shared ASCII test. Use the URL endpoint owned by globals-mojo for
string requests. Check the selected scheme, then use the host, port and
path of that endpoint. `src/http/tables.ts` supplies the Node method and
status names. Look up a single status directly and build the whole
map only for `STATUS_CODES()`. Check both against the reference. `src/http/handles.ts` owns each shared connection
and message lifetime. The listener owns accepted exchanges.
The agent grants leases by key. Reuse requires a live connection
with the previous message fully drained.
The server stops accepting before reporting close. Outstanding requests
finish or receive cancellation once.

`src/http/{incoming,outgoing,response}.ts` adapt message bodies to
the stream service. `src/http/upgrade.ts` transfers the connected socket
and all read-ahead to the caller. Use the single [HTTP/1 parser and
writer](https://github.com/tsoniclang/globals-mojo/blob/main/docs/network/http.md).
Do not normalize duplicate fields until the public header view asks
for it. A response can emit information before its final headers.
An abort, an expired request deadline or a framing error disallows reuse.
Preserve the first cause while releasing input, output and queued work.

An `Agent` is a `Copyable` handle to a mutable connection pool. Use
`copy(agent)` to share it with request options while retaining the
original handle. Both refer to the same pool. HTTP and HTTPS share the
private `AgentSlot` of `src/http/handles.ts`. The global factory supplies
that slot to the constructor. A request selects its pool through the slot.
The input type makes these two operations internal to the package.

The HTTP client takes the method, path, timeout and Host setting in
a private message record. Copy the supplied fields so later changes
by the caller have no effect. The public `Headers` methods copy the
values on reading and again on writing. Both protocols use this path. A
manager can keep TLS connection defaults for a secure agent. It
does not import HTTPS types.

## Pool

`src/http/agent.ts` owns the per-key and total limits, pending requests,
agent options and the lease from reservation through final use. Use
one explicit copyable holder per custom agent. The two unbounded global
agents have one identity each on a loop. Validate FIFO or LIFO and
reject zero total capacity. Zero per-key capacity or zero free limit
selects the respective Node default. A lease reserves its slot before
a connect and releases it after H1 completion, upgrade, cancellation,
or failure. Queued requests wait on the shared loop signal. On wake
check the limits again. Do not block an unrelated eligible key behind
a full one. A queue ends if its request closes.

`src/http/pool.ts`, `pool.rules.json` and `pool.mojo` supply the native
agent identity. Store idle transports in the single
[transport store](https://github.com/tsoniclang/globals-mojo/blob/main/docs/network/design.md#idle-transports)
in `network/pool`. Pass the agent limits, checkout order and duration to
that store. Do not evict an earlier arrival when the idle limit is full.
Retain the descriptors of active connections separately for `destroy`.
Destroy closes the active and idle descriptors, with generation checks
for connects still in progress. It leaves the agent usable. Native
operations are confined to the loop. Handle copies, table lookup and
updates need no external input, callback or fallible host operation.
Use the shared nonthrowing descriptor close and release entries once.

## Exchange

`src/http/handles.ts` owns shared incoming and outgoing handles. One
incoming cursor, one UTF-8 decoder and one trailer record serve all
readers. Each handler receives fresh wrappers. Complete with the last
body byte when framing permits it. Breaking iteration before completion
aborts the connection. `src/http/request.ts` retains the first final
response across natural completion of the exchange or connection.
A request's explicit `close()` or `abort()` releases its saved reply.
After either operation a new handler stays silent and a new `response()`
reports the failure or `ERR_STREAM_PREMATURE_CLOSE`. A waiting caller
already given a reply keeps it. Awaiting or cancelling one waiter does
not take another waiter's response. Abort records `ECONNRESET: The request
was aborted` before waking response waiters. Use the exchange rejection
path without raising a second error event. Client rejection discards
the connection through its lease. Server rejection lets the server send
its final error response. Start handlers in registration order.
Pass each returned handler task to the shared background dispatch operation,
which also reports late failures. The request owns a single response reader
registration. The reader fails its exchange before its task completes so
that releasing the registration cannot cancel a pending failure callback.
Releasing it cancels the reader after the current turn.
Unlink each wait before releasing its last owner.
Allocate a slot's list on first subscription or when storing its error route. A
notification with no listeners starts no background work.
Use the parsed head directly for routing. Create public Headers once
for each handler. Automatic fields belong to serialization alone.

`src/http/outgoing.ts` freezes fields before the first write.
The same task prepares and sends a normal write. A synchronous flush
or informational reply passes the already prepared batch to that task. A complete
body in end can supply its byte length at that point. For streamed
output use the shared `Output` and `Payload`. Each write has one
position in the transport order, including informational responses
and synchronous flush requests. Resolve an end after sending all its
bytes, independently of reading the response. Hold no guard across
a wait or application call.

`writeHead` commits the headers immediately and keeps their bytes until
the first write, end, explicit flush or the scheduled immediate. A later
header change fails. Combine a head, body and terminator of up to 16 KiB
in one write. The transport has no vectored writes. Send larger bodies
separately without copying a fixed-length payload. A HEAD response, 204
or 304 can specify a length and emits no body. HTTP/1.0 receives no
automatic 100 Continue. Send a stream of unknown length to a 1.0 peer
without chunk framing and close to delimit it.

Supply Date unless the program set it. `src/http/clock.ts`, its rules
and Mojo companion use the [shared real-time clock and UTC formatter](https://github.com/tsoniclang/globals-mojo/blob/main/docs/web/date.md).
Keep the text for the current second on the program loop. The fixed
clock and bounded calendar conversion cannot fail or call program code.
For a persistent response add Connection keep-alive and Keep-Alive
with the configured timeout in whole seconds when appropriate. Retain
an explicit close and the peer's decision against reuse.

`src/http/listener.ts` owns accepted exchanges, limits and timeouts.
Reuse the net listener. Hold at most the previous body and its read-ahead.
Use the connection of the accepted wire directly for reads and final
shutdown. The exchange owns a handle for messages and asynchronous
writes. Select an expectation handler synchronously and wait only for
an actual rejection write. Begin an output wait only while a response
is still open.
Dispatch one request at a time, preserving the unconsumed bytes for the
next head. Start every attached handler in registration order, even
when an earlier handler waits. Observe each returned task independently
through the common background dispatch operation. Detached calls
keep their arguments alive through settlement. An upgrade takes
over the socket and keeps a separate lifetime. Drain unread input only after
the response ends. A task started by a handler can continue reading
after the handler returns. Report late failures even after
the exchange closes. A handler failure sends 500 if the final head was not sent,
otherwise ends that transport. For 500 use a nonpersistent response,
shut down output and drain under the shared connection close deadline.
This keeps unread request bytes from resetting the answer. Report it through the server without
stopping the listener. On close, end idle connections and wait for active
responses. A handler can return before the response ends. Once the request body completes,
start one read of at most 16 KiB even when a handler is waiting. Notify
response close on EOF. If output ends first on a persistent connection,
finish the same read under the idle deadline before starting a new
receive. Preserve all its bytes for the next head. If read-ahead is already present, wait for the output or explicit
closure without reading again. Transfer an upgraded duplex and all
read-ahead only with both Upgrade and the Connection upgrade token
and a registered listener. Otherwise process it as a request. Close an
unhandled CONNECT. HTTP/1.1 requires Host. Send 400 on a missing Host.
On parse failure, header overflow or request expiry a client error
listener takes control of the duplex only after a successful call.
A throwing listener leaves closure to the server. Without a listener,
send a closing 400, 431 or 408 respectively unless final output has
already started. Never send a second answer. A failing response handler closes the affected exchange,
then the remaining listeners still observe any later handler failure.

One deadline covers each head and a second covers the request including
that head. Never renew either on an incoming byte. Decode available
bytes before suspending. Arm the header deadline only for an unfinished
head and the request deadline only while input remains. Arm them before
the first wait or handoff to a handler. A disabled idle timer needs
no callback. An active deadline remains armed across later reads. Enforce the 16 KiB byte
limit, the configured field count, keep-alive idle limit and requests
per connection. `src/http/deadline.ts` owns cancellable timers, using
the loop's refresh operation only for activity-based idle timers.
Keep a single keep-alive timer on each accepted peer. Refresh its
deadline when that peer starts waiting for the next head. Replace
it if the configured duration changes or the timer has fired.
The timer closes only an idle peer. Arrival of input ends idleness
before any wait on a partial head. A zero duration disarms the timer.
A deadline with no duration needs no access to a timer handle.
No expiry callback owns its source. Check a trickled head, a delayed
body, pipelined requests and a handler failure before and after the
first final head.

## Native rules and proof

`test/platform/response-release.ts` drops response waiters before and
after registering the surviving waiter. Check a successful response
and a separately aborted request. The remaining waiter must receive
its own result without a lost wake. In the common `http/delivery.ts`
client check removal during dispatch, then a 204 response by task and
handler after natural completion, explicit close and abort.

All parsing, policy and events stay in Tsonic. Native calls use the
socket layer's lifetime and failure rules. Do not enter application
code while holding a native loan. Close, cancellation, a throwing
callback and final delivery each end a registration at most once.
A single loop owns every agent and its pending handlers.

Check loopback client and server, repeated headers, streaming with
backpressure, informational responses, trailers, timeout, failed
request body, pipelining, connection reuse, CONNECT and upgrade with
a nonempty head. Verify every byte split in the shared parser.

The installed client in `test/network/http.ts` exercises a pipelined
pair with a slow first response, a stalled body, a trickled head, an
idle connection, a header count limit, a byte limit and a request count
limit. Use raw TCP for the bytes seen on the wire. Send one ordinary
request after handler failures both before and after a final head.
Have one listener wait for a later one, then check that its failure
after the response still reaches the server. Exercise nonempty read-ahead
during upgrade. Compare the actual method
and status tables against `node:http` in `test/network/pressure.mjs`.
The shared raw client checks the bodyless, legacy, upgrade, error and
default header cases. Also test deferred consumers, EOF during a
handler, a throwing client error listener and the pending read with
a second request arriving when the response ends. Repeat the last
case 10,000 times at 20 ms on one connection. Compare a 12-byte
answer on 100 connections and a 100 MB transfer with Node on a single
server thread, measuring time, CPU and peak resident memory.
`npm test` runs `node test/network/measure.mjs race` for the delayed
requests against the installed server in `test/network/measure.ts`.
Run `node test/network/measure.mjs speed` separately on an idle host.
Both modes use the same connection and response checks.
Measure each server's user and system time separately through
`resourceUsage()` (Linux getrusage). Sample on the same control
connection just before and after each timed workload. Keep elapsed
time, peak memory and main thread time as separate measurements.

### Loopback measurements

The two servers run on an AMD Ryzen 9 5900X, Linux
7.0.0-44-generic on Ubuntu 26.04.1 x86-64. Node 26.13.1 runs the
JavaScript server and both clients. Mojo 1.3.0 builds the installed
Tsonic program with node-mojo 0.1.0 (`4015bfc`) and the shared
network files of globals-mojo `637581a`. With CPUs 0 and 1 allowed,
the runner pins each server to CPU 0. The client inherits the allowed set. The short run uses
100 persistent connections, 10 warm-up and 500 measured requests each.
The large run transfers one 100,000,000-byte body. A separate test of
delayed requests runs on the same CPU set.

Each column gives the median of five paired runs. CPU totals and their
components have independent medians. Memory is the server process peak.
These figures cover only the measured local workload.

| Server | Reply size | Elapsed s | User s | System s | Total CPU s | Peak KiB | Replies/s |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Node | 12 bytes | 0.8485 | 0.3760 | 0.4330 | 0.8196 | 84,580 | 58,928 |
| Mojo | 12 bytes | 0.8042 | 0.3740 | 0.4205 | 0.7813 | 12,764 | 62,171 |
| Node | 100 MB | 0.1220 | 0.0174 | 0.0474 | 0.0661 | 161,620 | 8.20 |
| Mojo | 100 MB | 0.0977 | 0.0061 | 0.0525 | 0.0578 | 108,980 | 10.24 |

### Files of http

- `src/http/__init__.mojo`
- `src/http/agent.ts`
- `src/http/client.ts`
- `src/http/clock.mojo`
- `src/http/clock.rules.json`
- `src/http/clock.ts`
- `src/http/deadline.ts`
- `src/http/handles.ts`
- `src/http/headers.ts`
- `src/http/incoming.ts`
- `src/http/listener.ts`
- `src/http/options.ts`
- `src/http/outgoing.ts`
- `src/http/pool.mojo`
- `src/http/pool.rules.json`
- `src/http/pool.ts`
- `src/http/request.ts`
- `src/http/response.ts`
- `src/http/server.ts`
- `src/http/tables.ts`
- `src/http/upgrade.ts`
- `src/http.ts`
