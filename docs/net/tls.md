# node:tls

The [common tls contract](https://github.com/tsoniclang/node-js/blob/main/docs/net/tls.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/tls` of node-js.

## Settings and sessions

`src/tls.ts` owns public clients, servers and constructors. Take the
portable classes and shared input checks from `src/tls/options.ts`.
Use the same `socketValues`, close path and transport event delivery as
`node:net`. Reading a decrypted stream does not require a second reader.
`src/tls/handles.ts` connects each Socket to the
[shared TLS session](https://github.com/tsoniclang/globals-mojo/blob/main/docs/network/tls.md).
No second OpenSSL loader or separate readiness registration. Retain
certificate, authority and key material needed for a handshake in the prepared context.
A client opens a new transport. A server starts TLS on its accepted
socket. Only the session drives that descriptor.

Prepare client settings inside `connect`. Prepare server and standalone
contexts synchronously at construction or replacement. Reject
a handshake without the required trust or name before reporting a
secure event. A failed handshake reports the original error before
releasing its client count. Even a listener already closing must see
each such error before close resolves. On last release of an established
session use the shared immediate close operation. It cannot retain a
descriptor, start a wait or write over an interrupted record. After
both close alerts the final descriptor shutdown is cleanup. An abrupt
EOF without close_notify remains an error.
Report the selected protocol, peer certificate, cipher
and negotiated parameters from that session. A requested client
certificate and required authentication are independent options.
Timeout, shutdown and explicit destroy share the transport lifetime.
Accept TLSv1 and TLSv1.1 as version bounds at context creation.
At connection time use the intersection with TLS 1.2 and TLS 1.3.
An empty intersection fails with ERR_TLS_INVALID_PROTOCOL_VERSION
before the first handshake byte. Do not silently extend the upper bound.
The shared server handshake deadline includes asynchronous selection.
A timed-out handshake aborts before any secure event. HTTP header and
request limits apply separately.

`getTicketKeys` returns an owned opaque copy, valid on another server
of the same provider. `setTicketKeys` validates the length before changing
state and names the expected byte count on failure. The length is the
result of SSL_CTX_ctrl with SSL_CTRL_GET_TLSEXT_TICKET_KEYS and a null
destination. Use the corresponding get and set operations. Never
reimplement ticket protection in the library. HTTPS uses the same
context operations. The shared `test/network/tls.mojo` in globals-mojo
checks transfer, resumption and wrong lengths. A TLS or HTTPS listener
supplies the two client verification flags and ordered authorities to
the [shared server context](https://github.com/tsoniclang/globals-mojo/blob/main/docs/network/tls.md#context-lifetime).
OpenSSL uses the resulting session ID context for the default listener
and for a server selected by name.

## Implementation

`src/tls/settings.ts` prepares one context from the algorithm, version,
trust, certificate and key options. Split a nonempty cipher setting on
colons. Ignore empty entries and reject a list of only separators.
Place entries beginning with `TLS_` or `!TLS_` in the TLS 1.3 group,
all others in the older group. Submit both lists to the
[shared context](https://github.com/tsoniclang/globals-mojo/blob/main/docs/network/tls.md).
OpenSSL ignores unknown names inside a list in which another name fits.
A list with only TLS 1.3 suites cannot negotiate TLS 1.2 even when
the caller sets that maximum. Fail at handshake for an empty intersection.

Pass borrowed credentials only until
the corresponding OpenSSL operation returns. For a server, retain the
SNI and ALPN callbacks once. A handshake uses the settings captured at
accept. A null SNI result means its current default context. A selected
context and protocol go to the shared selector before processing resumes.
Reject an unoffered protocol and report a throwing callback to the
server. Replacing a context validates and prepares the new one first,
leaving the old one in service on failure. Keep the original callbacks
and their lifetime across a replacement. The shared `src/tls/handles.ts`
builds and updates the listener for TLS and HTTPS. Both use the same
context preparation and callback selection. Re-export `SecureContext`
from this private file. Its native handle and the private context
accessor are in `src/tls/handles.mojo` and `handles.rules.json`.

`src/tls/peer.mojo` reads the peer certificate from a living session.
Serialize subject and issuer attributes as Node records. Preserve
repeated names, escape strings, copy alternative names and dates, and
use OpenSSL's SHA-256 fingerprint of the certificate. Null means no peer
certificate. `src/tls/identity.ts` checks the public value, including a
certificate constructed by the caller. An IP address needs an exact
IP match. DNS alternative names take precedence over a common name.
Allow a single wildcard only in the first label with at least two further
labels. A first label containing `xn--` must match literally.
Distinguish a malformed quoted alternative name from a mismatch.
This operation never replaces OpenSSL chain and name verification on
a live connection.

## Native rules and proof

`test/platform/handshake-release.ts` releases the connect task after a
passive TCP peer has read the first handshake bytes. The peer observes
EOF or reset. The common client separately checks peer-initiated close.

OpenSSL calls and stored session inspections follow the shared rules.
`src/tls/handles.mojo` keeps the opaque SecureContext identity of the
shared context. Wrapping and unwrapping it cannot fail since these
operations only retain that reference. `src/tls/__init__.mojo` owns
protocol and cipher inspection and obtains the peer certificate
from the live session for `peer.mojo`. List ciphers from a temporary OpenSSL
context. Include the two TLS 1.3 CCM suites in the discovery request and
list only suites OpenSSL supplies. Node 26.13.1 returns these names even
though they are absent from the OpenSSL default list. Do not change the
defaults in contexts used for handshakes.
All symbol lookup and certificate conversion are fallible operations
on the program thread. Native code with
`src/tls.rules.json` owns its copied output, releases references on
failure, runs only on the loop thread and can fail on malformed or
absent data as the form specifies. Infallible getters inspect fields
already obtained. No program callback enters from C.

Check local trusted and untrusted handshakes, host mismatch, accepted
and rejected settings, ALPN, inspection, byte and text writes, timeout,
premature close and the last use of each listener. The installed
`test/network/tls.ts` client uses two local certificates generated by
`test/network/pressure.mjs`. Check a context replacement on a live server
with a retained SNI callback. Verify both certificate snapshots against
Node's readings of these same certificates. Start a large final write
while the server sends its close alert before consuming the data.
Require delivery of every byte and both shutdown directions.
Reject ten concurrent connections with the wrong trust root, verify
one error per connection, then serve a valid peer on the same listener.
Repeat with the replacement context, close the service after the clients
reject, and verify the full error count when close completes.

### Files of tls

- `src/tls/__init__.mojo`
- `src/tls/handles.mojo`
- `src/tls/handles.rules.json`
- `src/tls/handles.ts`
- `src/tls/identity.ts`
- `src/tls/options.ts`
- `src/tls/peer.mojo`
- `src/tls/settings.ts`
- `src/tls.rules.json`
- `src/tls.ts`
