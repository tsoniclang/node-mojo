# node:https

The [common https contract](https://github.com/tsoniclang/node-js/blob/main/docs/net/https.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/https` of node-js.

## Composition

`src/https.ts` owns overloads and the secure agent.
`src/https/options.ts` owns settings. `src/https/handles.ts` supplies
a TLS connection to the existing HTTP client and `src/https/server.ts`
uses HTTP’s server path. The HTTP and HTTPS server wrappers retain the
[shared TLS listener](tls.md#implementation). Hand
the closed endpoint associated with a failed handshake to
`onClientError`, as well as reporting the error to `onError`. A
successful connection starts TLS listeners before HTTP on the same
endpoint so they observe the established protocol and server name even
if the first request ends the connection immediately. Keep host verification and
the HTTP Host field separate. Include verification and credential
settings in reuse decisions. Never reuse an authenticated connection
under a different trust policy. Secure settings are prepared before
a message is written. An unsuccessful handshake delivers no request.

Project the request into the HTTP message record and supply the TLS
destination separately. Store agent TLS defaults in a `ConnectOptions`
record with no destination yet. Apply only the supplied policy fields,
leaving the address and port to the request. The dependency runs from
HTTPS to HTTP.

Reuse belongs to the selected agent only. Identify the peer by hostname
and port and include the effective SNI, ordered ALPN, protocol and
version bounds, cipher, signature and curve settings, verification
flag and credential contents. Use length-delimited components with
distinct absent and empty forms. Use the existing digest operation on
sensitive inputs so no idle key holds a credential or passphrase.
All current clients have the same local binding and address family
selection. The public form has no custom client identity callback.
If one is exposed, forbid reuse between different callbacks. Check
each identity and policy component in isolation, especially a verified
request following one that permitted an untrusted peer.

A secure server ends listening through the HTTP server's close path.
Active sockets retain their TLS session through HTTP body completion.
Upgrade ownership includes the secure channel and any read-ahead.

An `Agent` is a `Copyable` handle to a mutable connection pool. Use
`copy(agent)` to share it with request options while retaining the
original handle. Both refer to the same pool. HTTP and HTTPS share the
private `AgentSlot` of `src/http/handles.ts`. The global factory supplies
that slot to the constructor. A request selects its pool through the slot.
The input type makes these two operations internal to the package.

## Native rules and proof

There is no separate native HTTPS file. TLS owns handshake and shutdown
errors and HTTP owns protocol errors. Each handler runs on its original
loop and ends under the common subscription rules. Check secure GET and
streamed responses, bad names, untrusted credentials, settings, ALPN,
timeout, server closure, errors after headers and listener release.

`test/network/https.ts` uses the two identities from
`test/network/pressure.mjs`. Count TLS handshakes at the server, then
repeat an identical request to confirm reuse. Vary one key field at a
time. Check the peer name, port and every exposed selection, verification
and credential input. Exercise a rejected trust check directly after
a request that bypassed verification. An invalid client credential or
key pair fails before checkout. Use two distinct ports for the two
listeners, with the same agent and a total limit of one.

### Files of https

- `src/https/handles.ts`
- `src/https/options.ts`
- `src/https/server.ts`
- `src/https.ts`
