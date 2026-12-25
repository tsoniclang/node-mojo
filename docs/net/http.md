# node:http

The [common http contract](https://github.com/tsoniclang/node-js/blob/main/docs/net/http.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/http` of node-js.

## Messages and agents

`src/http.ts` owns the public overloads. `src/http/{headers,options}.ts`
are the portable sources from node-js. The private `src/network/token.ts`
is the shared ASCII test. Use the URL endpoint owned by globals-mojo for
string requests. Check the selected scheme, then use the host, port and
path of that endpoint. `src/http/tables.ts` supplies the Node method and
status names. Look up a single status directly and build the whole
map only for `STATUS_CODES()`. Check both against the reference. `src/http/handles.ts` owns each shared connection
and message lifetime. `src/http/{client,server}.ts` accept requests and
manage listening, reuse, idle limits and cancellation. An agent queues
work by connection key and returns only a live, fully drained connection.
The server stops accepting before reporting close. Outstanding requests
finish or receive cancellation once.

`src/http/{incoming,outgoing,response}.ts` adapt message bodies to
the stream service. `src/http/upgrade.ts` transfers the connected socket
and all read-ahead to the caller. Use the single [HTTP/1 parser and
writer](https://github.com/tsoniclang/globals-mojo/blob/main/docs/network/http.md).
Do not normalize duplicate fields until the public header view asks
for it. A response can emit information before its final headers.
An aborted, timed-out or malformed message invalidates its connection.
Preserve the first cause while releasing input, output and queued work.

An `Agent` is a `Copyable` handle to a mutable connection pool. Use
`copy(agent)` to share it with request options while retaining the
original handle. Both refer to the same pool. HTTP and HTTPS share the
private `AgentSlot` of `src/http/handles.ts`. The global factory supplies
that slot to the constructor. A request selects its pool through the slot.
The input type makes these two operations internal to the package.

The HTTP client takes the method, path, timeout and Host setting in
a private message record. Borrow the optional headers separately and
copy their fields only once. Use this form from both protocols. A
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
response for late access. Awaiting or cancelling one waiter does not
take another waiter's response. Start handlers in registration order.
Keep each task observed by the shared delivery service through failure,
including after close. Unlink each wait before releasing its last owner.

`src/http/outgoing.ts` freezes fields before the first write. A complete
body in end can supply its byte length at that point. For streamed
output use the shared `Output` and `Payload`. Each write has one
position in the transport order, including informational responses
and synchronous flush requests. Resolve an end after sending all its
bytes, independently of reading the response. Hold no guard across
a wait or application call.

`src/http/listener.ts` owns accepted exchanges, limits and timeouts.
Reuse the net listener. Hold at most the previous body and its read-ahead.
Dispatch one request at a time, preserving the unconsumed bytes for the
next head. Start every attached handler in registration order, even
when an earlier handler waits. Observe each returned task independently
through the common delivery service. Drain unread input after the
handlers return or the response ends. Report late failures even after
the exchange closes. A handler failure sends 500 if the final head was not sent,
otherwise ends that transport. Report it through the server without
stopping the listener. On close, end idle connections and wait for active
responses. A handler can return before the response ends. After the
request body, retain a single read of at most 16 KiB while waiting for
the end. Preserve its bytes for the next head. EOF or close ends the
wait. If read-ahead is already present, wait for the output or explicit
closure without reading again. Transfer an upgraded duplex and all
read-ahead to its handler. A client error listener receives control
of its duplex. A failing response handler closes the affected exchange,
then the remaining listeners still observe any later handler failure.

One deadline covers each head and a second covers the request including
that head. Never renew either on an incoming byte. Enforce the 16 KiB byte
limit, the configured field count, keep-alive idle limit and requests
per connection. `src/http/deadline.ts` owns cancellable timers, using
the loop's refresh operation only for activity-based idle timers.
No expiry callback owns its source. Check a trickled head, a delayed
body, pipelined requests and a handler failure before and after the
first final head.

## Native rules and proof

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
