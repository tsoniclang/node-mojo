# node:http2

The [common http2 contract](https://github.com/tsoniclang/node-js/blob/main/docs/net/http2.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/http2` of node-js.

## Protocol ownership

The pinned Tsonic files in the inventory own all public overloads,
settings validation, request options, response snapshots and waits.
`server.ts` adapts the net listener and socket handle. DNS, TCP,
deadlines and connection shutdown stay with the transport.
Secure clients offer h2 through ALPN. Secure servers default to h2 unless
configured otherwise. Both ends reject any negotiated protocol other than h2.
No HTTP/1 parser or pool runs on this connection.

`handles.ts` holds session and stream state. The loop reads one chunk
at a time and drains frame events in order. One writer takes output
until the engine has none. Register its wait before draining final
events so a submission during a close listener also wakes the writer.
Input, a submission or released receive credit can resume the task. This lets a reader advance a flow-controlled
write without a second write to the socket. `driver.ts` gives both tasks
to `watchSource` of `events/transport`. The source controls their lifetime.
Closing the socket and waking the writer ends both loops. The driver owns
protocol failure, graceful GOAWAY and cancellation. A client
waiting for the first peer settings closes its socket if the task is
released. A server exposes the session before its first settings.
Errors from synchronous and asynchronous session and stream handlers take the same path
through the server error listeners. `delivery.ts` passes each handler task
and its failure action to `dispatch` of `events/transport` as a background
call. It runs through settlement, even after closing the listener.

`test/platform/http2.ts` checks that releasing an unfinished connection
closes its TCP socket before any peer settings arrive. It also releases
a response wait and a server close wait while retaining another wait
on each source. Only the remaining waits may observe completion.

`session.ts` owns settings snapshots, ping acknowledgement and outgoing
requests. `channel.ts` adapts a stream to the existing read, completion
and write contracts. `fields.ts` orders pseudo-fields before other fields
and supplies HTTP/2 defaults. `delivery.ts` converts the protocol events
to operations on one stream, a session or a server. Keep read data until
consumed. Return connection credit for every DATA byte immediately
after feeding nghttp2. Return only stream credit as the program reads
the bytes. This bounds unread data per stream while other streams can
progress. Dropping a finished stream needs no further credit.
Close prevents new requests, drains live streams and
ends the transport. End of data and protocol close are distinct, since
data can remain readable after both ends have finished sending.

`engine.ts` declares the private Tsonic interface for nghttp2 ABI 14, version 1.69 or later.
The [shared library table](../design.md#5-native-dependencies) supplies the native filename.
[1.68](https://github.com/nghttp2/nghttp2/blob/v1.68.0/lib/nghttp2_session.c#L3620-L3640)
ends the connection on a request with an empty path or a status field.
[1.69](https://github.com/nghttp2/nghttp2/blob/v1.69.0/lib/nghttp2_session.c)
resets the stream and leaves other requests usable, as Node requires.
Check the version on session creation and report an older library by name.
A local or remote reset with an error other than CANCEL reports
`ERR_HTTP2_STREAM_ERROR` to the stream. Cancel and normal close before
the response finishes report premature close to the waiting reader.

`engine.mojo` loads the library on first session creation. `frames.mojo` contains
the C records and nonraising callbacks. nghttp2 owns HPACK, frame
validation, continuation, flow control, reset and GOAWAY. Use the
memory APIs and copy the produced bytes before reentering the engine.
Pass the priority record by pointer through submission. The data callback reads a submitted buffer until consumed. A following
write waits until the previous DATA has been sent. Trailers keep the
send side open until submitted. Push has no public operation.

## C boundary and lifetime

One native session owns its callback context at a stable address
through the final session deletion. No C function calls a program
handler. Store owned events and the affected stream id. Copy a header
or body only if it must survive the C call. Capture a failure inside
the nonraising callback and return the library's error status. Dispatch
after returning to Tsonic, outside every native loan. A reset ends
only its stream. A session shutdown stops new work, settles existing
streams and frees its callbacks, tables and transport once. All calls
and events are local to the session loop. State reads cannot fail.
Protocol operations, loading and transport can fail. Building a
field or settings record only appends owned data. Taking event fields
and payloads consumes already captured values. These operations need
no system calls and have no recoverable failure.
No native handle crosses the owning loop.

## Proof

In `test/native/callback.mojo`, Mojo 1.3.0 on Linux x64 with -O3 and independently with -O1 and address
checking counts 33 bytes of client preface and settings via a context
pointer. A thrown Mojo error caught by the send callback returns
NGHTTP2_ERR_CALLBACK_FAILURE (-902) to the session. No exception
crosses the C boundary. Keep this check with the c-ares callback test. The same program
rejects a peer with an invalid preface and verifies that a request
and reply larger than the initial windows stop and resume when
the corresponding application consumes bytes. The package check
creates a session and exercises its callback context.
Use installed clients for clear and secure sessions, streaming data,
trailers, settings, peer limits, stream reset, premature close, session
errors, timeout, cancellation and final listener release.

### Files of http2

- `src/http2.ts`, `src/http2/headers.ts`, `src/http2/options.ts`, `src/http2/sessions.ts`, `src/http2/state.ts`, `src/http2/streams.ts` are pinned from node-js.
- `src/http2/server.ts`, `src/http2/session.ts`, `src/http2/channel.ts`
- `src/http2/driver.ts`, `src/http2/handles.ts`, `src/http2/delivery.ts`, `src/http2/fields.ts`
- `src/http2/engine.ts`, `src/http2/engine.rules.json`, `src/http2/engine.mojo`
- `src/http2/__init__.mojo`, `src/http2/frames.mojo`
