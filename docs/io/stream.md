# node:stream

The [common stream contract](https://github.com/tsoniclang/node-js/blob/main/docs/io/stream.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/stream` of node-js.

## Sources and sinks

Pin `src/stream.ts` and the following Tsonic modules under `src/stream`.
The contracts and endpoint ownership are common. Their tests use
both the public functions and calls through interfaces.

| Files | Decisions |
| --- | --- |
| `contracts.ts`, `endpoint.ts`, `values.ts`, `state.ts` | Interfaces, source and sink handles, shared errors and state |
| `readable.ts`, `readable-core.ts`, `sequence-source.ts` | Read queue, backpressure and sequence ownership |
| `writable.ts`, `writable-core.ts` | Write order, end and drain |
| `duplex.ts`, `pass-through.ts`, `transform/{core,stage,state}.ts` | Independent directions, transformation and flush |
| `pipeline.ts`, `composition.ts`, `completion.ts`, `promises.ts` | End, failure ordering, observer and close |
| `consumers.ts` | Join byte chunks and incrementally decode text |
| `platform.ts` | Adapt the native endpoint without consuming bytes in a readiness notification |

A read yields fresh bytes or null at EOF. Empty data is distinct from
EOF. A waiting reader owns its registration until the next turn and
releases it on failure, close or cancellation. A second read fails
without disturbing the first. Keep complete writes in order, stop
accepting writes at end, finish them before signaling completion.
Close cancels pending work. Preserve the first failing stage and close
every other stage, including one whose construction fails partway.

## Native endpoints

`src/stream/__init__.mojo` and `src/stream.rules.json` own the program's
default water marks. One Defaultable state per loop stores the two
uint32 values. Node 26.13.1 on Linux starts at 65536 bytes and 16
objects. Get and set pass uint32 directly. Neither operation can fail,
because all representable inputs are valid. `src/stream/platform.mojo` and `src/stream/platform.rules.json`
supply handle adoption, take, ended, wait, detach, pause, write, end
and close. A NativePort keeps the native endpoint alive. An adopted
endpoint owns its close, a process stream wrapper only detaches.
Descriptor readiness uses the runtime, regular files use pool jobs and
an in-memory producer uses Signal. Readiness does not take data.

The endpoint belongs to its registering thread. Adoption, local flags
and detachment only change in-memory state. System operations report
their errors, including premature close. Deliver task failures at await.
No native operation borrows an input across a wait or executes a listener.

## Checks

Exercise empty chunks, busy reads, close before wake, early sequence
exit, writes blocked on a slow sink, final flush, failed transform
construction, completed pipelines, a sink failure and a borrowed process
descriptor still usable after closing a wrapper.
