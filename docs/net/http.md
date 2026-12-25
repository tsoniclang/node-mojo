# node:http

The [common http contract](https://github.com/tsoniclang/node-js/blob/main/docs/net/http.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/http` of node-js.

## Messages and agents

`src/http.ts` owns the public overloads. `src/http/{headers,options,state}.ts`
own the reference data. `src/http/handles.ts` owns each shared connection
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
