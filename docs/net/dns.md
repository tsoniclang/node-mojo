# node:dns

The [common dns contract](https://github.com/tsoniclang/node-js/blob/main/docs/net/dns.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/dns` of node-js.

## Two resolvers

`src/dns.ts` owns validation and result selection. `src/dns/promises.ts`
forwards the public declarations. Pin `src/dns/records.ts` for portable
record classes. System address and reverse service lookup run on the
existing pool through the [shared address layer](https://github.com/tsoniclang/globals-mojo/blob/main/docs/network/socket.md).
Keep the selected family, order, flags and port. Never consult a
configured raw resolver for a system lookup.

`src/dns/__init__.mojo`, `src/dns/query.mojo` and `src/dns.rules.json`
use c-ares 1.34.6, libcares.so.2, only for explicit raw queries. Load
at first query. Configure the channel with its owning resolver's
servers, local address and retry settings. Wait on the runtime loop
for c-ares descriptors and the next timeout. Apply the ready events
through ares_process_fd and re-evaluate the interests. Cancel the
timer and waits before destroying the channel. A new setting affects
only the resolver on which it was set. No service thread.

## Results and errors

The native query owns its context until c-ares completes, including
a synchronous callback, failure or cancellation. The nonraising C
callback copies the record data before c-ares releases it. Tsonic
performs public dispatch after returning from C. Preserve response
order, optional fields, repeated text chunks, TTL and empty records.
Map c-ares status from its numeric value. A cancellation cannot produce
a second visible result. Each resolver belongs to a single loop thread.
Stored options can be read without failure. Construction of an ordinary
resolver does not load a library. Missing c-ares and system errors are
delivered to the calling operation.

## Proof

The Mojo 1.3.0 ABI probe on Linux x64 passes the same context through
an ares_gethostbyname callback for the literal loopback address under
-O3 and -O1 with AddressSanitizer. The installed local DNS control
checks all record families and a sparse response. Include cancellation,
server changes, reverse lookup, family selection and a missing library.
