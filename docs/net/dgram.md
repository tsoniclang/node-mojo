# node:dgram

The [common dgram contract](https://github.com/tsoniclang/node-js/blob/main/docs/net/dgram.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/dgram` of node-js.

## Datagram delivery

`ref()` and `unref()` leave the socket unchanged, including after
close. A socket alone cannot hold the program open. The public
socket has no observable reference flag.

The public `src/dgram.ts` and `src/dgram/state.ts` are pinned from
node-js. They own port checks, accepted sends, connect state and the
close barrier. The private `src/dgram/handles.ts` owns one endpoint and
its listener lists. `src/dgram/platform.ts` supplies the operations used
by the public wrapper. `src/dgram/delivery.ts` owns receive and dispatch.
The [shared socket layer](net.md) owns calls to the operating system.

Create the descriptor on first bind, implicit bind or valid group
request. Select an ephemeral port for a send without a binding. A
numeric destination goes directly to the socket. A host name uses the
loop's resolver worker. A missing destination host chooses the matching
loopback address. Check for close after a wait. Reject port zero for
send and connect. It is valid for bind. A connected socket sends only
to its peer. Disconnect clears the peer, preserving the kernel's local
address and port even if it assigns port zero.

Try a send immediately when no other send is queued. Wait for a turn
behind an earlier sender and for writability when the socket is full.
Serialize such waits with `Turns`, counting queued bytes and datagrams
until each operation finishes or is cancelled. Close waits for sends
accepted before close. An error from one send leaves later sends usable.

The receive task retains a weak endpoint across waits. Read until the
queue is empty or 32 packets have been received, then wait for readiness
or give another task a turn. A closed socket interrupts the wait and
prevents delivery of another datagram. Report an ICMP refusal through
the error listeners and keep receiving. Never split a send or combine
datagrams.

Each read uses the socket layer's loop-local 64 KiB buffer. The result
owns its exact byte list and sender address. Preserve an empty datagram.
Snapshot listeners for a packet and skip detached entries. The last
entry in the snapshot can take the list, so a single listener receives it without a
second byte copy. Each earlier listener owns a copy. Observe each
returned task in the background through `dispatch` and forward failures to the error
listeners, including after close. A close during callback dispatch
finishes the current snapshot before the close notification.

## Native rules and proof

No new native boundary is needed. The socket layer checks the descriptor
and owns Linux options, nonblocking calls and readiness waits. Apply
reuse and IPv6-only options before bind and requested buffer sizes after
bind. Buffer queries use the kernel's size. Before bind, buffer access
gives `ERR_SOCKET_BUFFER_SIZE` and address, TTL and flag access give
`EBADF`. Group membership uses the specified interface, assigning an
implicit local port when necessary.

Check IPv4 and IPv6 loopback, connected and unconnected sends, a late
lookup result, an empty packet, listener failure, close during delivery,
subscription removal, option errors and multicast membership on loopback.
On Linux the IPv4 maximum UDP payload is 65,507 bytes. IPv6 accepts
65,508 and reaches 65,527 bytes. Check `EMSGSIZE` one byte above each
limit. On macOS the default limit is 9,216 bytes for both families.
Both targets use the limit enforced by the host. Check a small packet
on the same socket after the rejected send. Compare 200,000 loopback
round trips of 64 bytes with Node.

### Files of dgram

- `src/dgram.ts`
- `src/dgram/delivery.ts`
- `src/dgram/handles.ts`
- `src/dgram/platform.ts`
- `src/dgram/state.ts`
