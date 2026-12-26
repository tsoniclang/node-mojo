# node:net

The [common net contract](https://github.com/tsoniclang/node-js/blob/main/docs/net/net.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/net` of node-js.

## Boundaries

`src/net.ts` owns TCP and local Socket and Server objects. Pin
`src/net/{addresses,blocklist,closed,ip}.ts` for the platform-independent
records and checks. `src/net/socket.ts` adapts the
[shared socket](https://github.com/tsoniclang/globals-mojo/blob/main/docs/network/socket.md)
to one endpoint lifetime. Numeric conversion does not trigger lookup.
Preserve local binding, family selection, IPv6 scope and requested
options. Reject invalid addresses in the operation which accepts them.

## Address rules

`src/net/handles.ts` exposes the private `BlockListHandle` and `blockRules`
from `src/net/blocks.ts` to the common wrapper. Use the address parsers
from `src/net/ip.ts`. Block list operations use the numeric part of IPv6
before a zone suffix. Parse addresses into four network-order words, with
IPv4 in its mapped representation. Format those words as IPv6 text for
the exact key. The map keeps the latest textual rule for that key.
Only convert the IPv4 prefix length to its mapped equivalent after
validating the original value. Compare full words followed by the
remaining high bits. Compare range endpoints in network order. A plain
IPv4 lookup can use an IPv6 range only when both ends are mapped, as in
Node 26.13.1. A plain IPv4 lookup does match the IPv6 subnet `::/0`.
Return a fresh array with exact rules first, then subnets and ranges
in reverse insertion order within each group. Verify duplicate mapped
addresses and both spellings of a lookup in the prefix client.

## Private files

Use the [shared transport](https://github.com/tsoniclang/globals-mojo/blob/main/docs/network/design.md)
from `src/network/`. Pin address, socket, context and tls with their
native modules and rules, `connection.ts`, `turns.ts`, `src/system/openssl.mojo`,
`selection.mojo` and `src/streams/wait.ts`. The shared sources own
the Linux socket, OpenSSL and resolver operations and their effects.

- `src/net/options.ts` checks address and path inputs, chooses the
  family and converts native addresses to public values. The optional
  local bind uses the shared connection before any connect attempt.
  `options.mojo` and `options.rules.json` supply the two defaults.
  Program-thread reads and updates need only the calling thread's
  `Defaultable` state. The native getters and setters cannot fail,
  run application code or store a loan. The setter's public range
  check precedes the native update. `__init__.mojo` marks the package.
- `src/net/socket.ts` owns the connection, its byte directions,
  single-reader check, pause, decoder, timeout and completion. The
  wrapper retains the endpoint's listeners across a reconnect.
  The wire retains its first failure before calling error listeners.
  This includes a connect, drain or timeout listener throwing directly
  or returning a failing task. The `net/callbacks` client checks both.
  A late `finished()` waiter gets that failure. Closing before both
  directions finish without an earlier failure gives a premature close.
  A new connection gets a fresh state. Outstanding operations stay
  with the old connection, including cancellation and close errors.
  Count output when queued and input when received. Each wire uses
  the byte high-water mark of `node:stream` at creation. Once the
queued writes reach it, issue one drain when the queue empties if the
write side is still open.
  An interrupted write cannot leave bytes counted in the queue.
  Keep one idle
  timeout on the loop until activity, close or a timeout change.
- `src/net/server.ts` owns the listener and accept operation. Once the
  socket is listening, arm one accept. The accept loop refers to the
source weakly. A connection has one shared lifetime across callbacks.
  A separate count and waiter list let the server wait for the last
  close without retaining an accepted connection. Record only clients
  admitted under the limit. Transport callbacks wrap the same private
  handles for TCP and TLS. Start connection listeners before handing
  the endpoint to the application protocol. A complete first request can
  already be waiting in the input and may immediately close that endpoint.
  Both groups use the same ordered delivery and error handling.
  Copy the current TLS settings under a short
  lock when admitting an incoming connection. Replace the whole prepared
  setting in one operation and release the previous setting outside the
  lock. No selector runs under the lock. Report a failed handshake to
  the ordinary server error listeners and the private handshake error
  listeners before releasing the count. HTTPS passes the latter the
  same, now closed, endpoint for its client error event.
  The last endpoint owner stops the transport. An accept loop ends
when that listener closes. Detached handlers use the common background
  dispatch path and can finish after the endpoint closes.

## Connections and listeners

`ref()` and `unref()` leave the socket unchanged, including after
close. Only background work extends main and the public
socket has no observable reference flag.

Connect waits for the shared nonblocking operation. On a writable wakeup,
the socket layer checks `SO_ERROR` before success. Read the local address
to select TCP options. Query the peer address when requested. The provider uses
the shared attempt limit until the caller sets a new default. Use the
per-call `autoSelectFamilyAttemptTimeout` when supplied. Reject zero,
and raise positive values below 10 ms to 10 ms in both the option
and the default setter as Node 26.13.1 does. The shared transport uses
the resulting limit without imposing a second minimum. Listen delivers the
bound address, including a port selected by the kernel. Admit clients only
under the configured connection limit. Close an excess client immediately.
A failed delivery closes the accepted connection. Stop accepting before waiting for live clients
when the server closes. Clean up an owned filesystem entry once.
An implicit host tries `::` first and `0.0.0.0` on EAFNOSUPPORT
or EADDRNOTAVAIL. A named host never falls back to a wildcard. The
[shared accept](https://github.com/tsoniclang/globals-mojo/blob/main/docs/network/socket.md)
retries a lost client immediately. On EMFILE, ENFILE, ENOBUFS or ENOMEM
report the failure, wait 100 ms on the owning loop and accept again.
Close interrupts the service. An option or name failure after accept
closes only that client and reports the error.
A socket's byte source and sink share its lifetime. End performs a
write half-close after buffered data. Reject further writes as soon
as output end is requested. Only a sent end, after flushing a TLS close
alert if applicable, together with input EOF completes the socket.
Either direction can finish first. Destroy rejects outstanding work
and stops future events. Use a loop timer for changed idle deadlines.

The loop which owns the socket invokes each listener. A connection,
read, write or bind error already has a receiver in the returned task.
Server errors also have the server's standing observer. `dispatch` observes
each handler task and closes its peer on failure. An error
thrown directly while invoking a connect, timeout or drain listener goes to the socket's
error listeners. If none receives it, or an error listener itself
throws, report it to the loop as an uncaught synchronous error.
`Server.closed()` waits for the existing close notification under the
[common contract](https://github.com/tsoniclang/node-js/blob/main/docs/net/net.md#waiting-for-server-close).
Use the same private `src/net/closed.ts` wait and the existing `onClose`
subscription in the shared `ServerHandle`. Net, TLS, HTTP and HTTP/2 delegate
to it and HTTPS delegates to HTTP. The service distinguishes an unused
server, an outstanding bind, a listener, a listener draining clients,
and a completed close. Its wait covers the listening and draining
states. Closing removes the listening socket immediately. If clients remain,
one background drain waits until the last client
leaves, even if the original caller drops its close task. Publish the
closed state before invoking any close listeners. The caller's task
owns its wake registration and detaches it on every exit. No timer or
polling is needed. Check multiple waiters, a dropped task and a call
before listening or after closure. On TCP and HTTP also start a
wait after close begins and verify the complete delayed reply.
Use the [common transport owner](../io/events.md#transport-delivery).
A subscription referring back to its own source must capture a weak
reference, for example `const source = socket.weak()` for a
`Shared<Socket>`. Capturing a strong reference there retains the source. No borrowed
data crosses a wait. The transport reports errors by code. Flag reads
are total, and operations accessing the descriptor are fallible.
Release a registration when its owner ends or on explicit detach, including
self-removal. A snapshot protects an active invocation through return. The shared socket page owns native rules.

## Proof

Exercise refusal, local port zero, local paths, alias close,
half-open peers, pending reads and writes, short writes, caller
cancellation and a listener which fails or closes the server.
`test/platform/socket-release.ts` releases an outstanding read, verifies
the next read receives the complete reply, and releases one close
waiter without affecting the others.
`test/platform/socket-lifetime.ts` drops a listening server without
calling close while a handler is blocked reading from its socket. Verify
the handler remains active after the listener is gone, reads and
echoes a byte, closes its peer and releases the captured owner exactly
once. Repeat under address checking.

Install `test/network/pressure.ts` once. End a socket with 50,000,000 bytes
while the peer sends EOF before reading. Verify all bytes arrive and both
directions finish. Run the same executable in two isolated Linux services
for a restricted descriptor limit and an unavailable IPv6 family. On macOS
use the same descriptor limit in a child shell. Exhaust descriptors and
release them on the first EMFILE. The waiting client receives data on Linux
and EOF on macOS. On both systems require exactly one EMFILE and a reply to
a fresh request. Without IPv6 require an implicit bind to 0.0.0.0 on Linux.
Run two more processes with a failing timer listener on a socket.
Without an error listener the reported location must be the throw
inside the timer listener. If an error listener throws instead, the
replacement failure must name its own source line.

### Files of net

- `src/net/__init__.mojo`
- `src/net/addresses.ts`
- `src/net/blocklist.ts`
- `src/net/blocks.ts`
- `src/net/closed.ts`
- `src/net/handles.ts`
- `src/net/ip.ts`
- `src/net/options.mojo`
- `src/net/options.rules.json`
- `src/net/options.ts`
- `src/net/server.ts`
- `src/net/socket.ts`
- `src/net.ts`
