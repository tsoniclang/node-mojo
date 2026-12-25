# node:tls

The [common tls contract](https://github.com/tsoniclang/node-js/blob/main/docs/net/tls.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/tls` of node-js.

## Settings and sessions

`src/tls.ts` owns public clients, servers and constructors. Take the
portable classes in `src/tls/options.ts` and `src/tls/support.ts`.
`src/tls/handles.ts` connects each Socket to the
[shared TLS session](https://github.com/tsoniclang/globals-mojo/blob/main/docs/network/tls.md).
No second OpenSSL loader or separate readiness registration. Retain
certificate, authority and key bytes only in the prepared context.
A secure connection over an existing Socket uses its descriptor and
read-ahead exactly once. Only the session drives that descriptor.

Validate settings and perform setup in the waiting operation. Reject
a handshake without the required trust or name before reporting a
secure event. Report the selected protocol, peer certificate, cipher
and negotiated parameters from that session. A requested client
certificate and required authentication are independent options.
Timeout, shutdown and explicit destroy share the transport lifetime.

## Native rules and proof

OpenSSL calls and stored session inspections follow the shared rules.
Any extra certificate extraction in `src/tls/__init__.mojo` with
`src/tls.rules.json` owns its copied output, releases references on
failure, runs only on the loop thread and can fail on malformed or
absent data as the form specifies. Infallible getters inspect fields
already obtained. No program callback enters from C.

Check local trusted and untrusted handshakes, host mismatch, accepted
and rejected settings, ALPN, inspection, byte and text writes, timeout,
premature close and the last use of each listener.
