# node:net

The [common net contract](https://github.com/tsoniclang/node-js/blob/main/docs/net/net.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/net` of node-js.

## Boundaries

`src/net.ts` owns TCP and local Socket and Server objects. Pin
`src/net/{addresses,blocklist,ip}.ts` for the platform-independent
records and checks. `src/net/handles.ts` adapts the
[shared socket](https://github.com/tsoniclang/globals-mojo/blob/main/docs/network/socket.md)
to one endpoint lifetime. Numeric conversion does not trigger lookup.
Preserve local binding, family selection, IPv6 scope and requested
options. Reject invalid addresses in the operation which accepts them.

## Address rules

`src/net/handles.ts` exposes the private `BlockListHandle` and `blockRules`
from `src/net/blocks.ts` to the common wrapper. Use the address parsers
from `src/net/ip.ts`. Block list operations use the numeric part of IPv6
before a zone suffix. Store addresses as four network-order words, with
IPv4 in its mapped representation. This makes a single exact key for
either spelling. The map keeps the latest textual rule for that key.
Only convert the IPv4 prefix length to its mapped equivalent after
validating the original value. Compare full words followed by the
remaining high bits. Compare range endpoints in network order. A plain
IPv4 lookup can use an IPv6 range only when both ends are mapped, as in
Node 26.13.1. A plain IPv4 lookup does match the IPv6 subnet `::/0`.
Return a fresh array with exact rules first, then subnets and ranges
in reverse insertion order within each group. Verify duplicate mapped
addresses and both spellings of a lookup in the prefix client.

## Connections and listeners

Connect waits for the shared nonblocking operation and validates the
reported peer and local identity before success. The provider initializes
its default attempt limit from the shared socket default. Use the
per-call `autoSelectFamilyAttemptTimeout` when supplied. Reject zero,
and raise positive values below 10 ms to 10 ms in both the option
and the default setter as Node 26.13.1 does. The shared transport uses
the resulting limit without imposing a second minimum. Listen delivers the
bound address, including a port selected by the kernel. Accept only
when a client can be given to the receiver. A failed delivery releases
the accepted connection. Stop accepting before waiting for live clients
when the server closes. Clean up an owned filesystem entry once.
A socket's byte source and sink share its lifetime. End performs a
write half-close after buffered data. Destroy rejects outstanding work
and stops future events. Use a loop timer for changed idle deadlines.

The loop which owns the socket invokes each listener.
Use the [common transport owner](../io/events.md#transport-delivery).
A subscription referring back to its own source must capture a weak
reference, for example `const source = socket.weak()` for a
`Shared<Socket>`. Capturing a strong reference there retains the source. No borrowed
data crosses a wait. The transport reports errors by code. Flag reads
are total, and operations accessing the descriptor are fallible.
Release subscriptions after a final event, explicit detach or failed
call, including self-removal. The shared socket page owns native rules.

## Proof

Exercise refusal, local port zero, local paths, alias close,
half-open peers, pending reads and writes, short writes, caller
cancellation and a listener which fails or closes the server.
