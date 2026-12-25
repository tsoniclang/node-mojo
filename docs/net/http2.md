# node:http2

The [common http2 contract](https://github.com/tsoniclang/node-js/blob/main/docs/net/http2.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/http2` of node-js.

## Protocol ownership

`src/http2.ts`, `src/http2/headers.ts`, `src/http2/options.ts` and
`src/http2/state.ts` own public overloads, validation, pseudo-header
rules and state. `src/http2/handles.ts` holds private native references.
`src/http2/sessions.ts` and `src/http2/streams.ts` own event delivery
and per-stream source and sink adapters. Only this provider uses HTTP/2.
Connect with the existing plain or secure transport. A secure HTTP/2
session requires h2 negotiation and uses the shared TLS ALPN setting.

`src/http2/__init__.mojo`, `src/http2/handles.mojo` and the corresponding
rules files use libnghttp2.so.14, tested with 1.68.0. Resolve symbols
at first session creation. nghttp2 already implements HPACK, frame
validation, continuation, flow control, reset and GOAWAY. A second
framer would duplicate those state machines. Feed the session with
the memory APIs. Transfer produced bytes before invoking nghttp2 again.
Wait on the underlying connection and resume sending only when output
space or a flow-control update permits. Credit input consumption when
the receiver takes data, bounding buffered bytes per stream.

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
Protocol operations, loading and transport can fail.

## Proof

Mojo 1.3.0 on Linux x64 with -O3 and independently with -O1 and address
checking emits 33 bytes of client preface and settings to a context
pointer. A thrown Mojo error caught by the send callback returns
NGHTTP2_ERR_CALLBACK_FAILURE (-902) to the session. No exception
crosses the C boundary. Keep this check with the c-ares callback test.
Use installed clients for clear and secure sessions, streaming data,
trailers, settings, peer limits, stream reset, premature close, session
errors, timeout, cancellation and final listener release.
