# node:dgram

The [common dgram contract](https://github.com/tsoniclang/node-js/blob/main/docs/net/dgram.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/dgram` of node-js.

## Datagram delivery

`src/dgram.ts`, `src/dgram/handles.ts` and `src/dgram/state.ts` own
a single socket lifetime, endpoint settings and listener snapshots.
Use the shared [socket layer](net.md) for address conversion, handle
creation and waits. An unbound send obtains a local endpoint. A
connected socket sends to its selected peer. Preserve disconnect and
rebind rules and report misuse through the operation's error path.

Each received datagram carries a separate address and byte length.
Own both before listener delivery. Preserve an empty packet as data.
Never split one send or put two receives in one callback. Preserve
slice boundaries and address family. Socket options for buffers,
broadcast, multicast TTL, membership and outgoing interface go directly
to the appropriate setsockopt family. Distinguish interface choice
from a membership address.

## Native rules and proof

One loop thread owns state, timers, address lookup results and callback
dispatch. Numeric predicates and inspection of stored fields are total.
Descriptor options, lookup, bind, connect and sends can fail. A close
cancels the receive wait and releases pending operations once. Detach
before ending each kept listener. No program code runs from a C callback.

Test local IPv4, IPv6 where available, connected and unconnected sends,
an empty packet, byte offsets, overlapping close, option errors,
detached callbacks, listener failure and a late lookup result.
