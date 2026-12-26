# node:assert

The [common assert contract](https://github.com/tsoniclang/node-js/blob/main/docs/host/assert.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/assert` of node-js.

## Checks

Pin `src/assert.ts` and `src/assert/strict.ts`. The strict module forwards
the same declarations. Tsonic owns all comparisons and message selection.
No native declarations, host coercion or global mutable state are needed.
The primitive comparisons have the semantics of the language. Never
round an integer through a platform Number.

Execute each tested action once. An expected exception compares its
message or exact leading code. Distinguish a failed action from a
failure raised by the subsequent assertion. Task checks await the
action within the check, deliver their own failure through the task,
and release a kept action on every exit.

## Proof

Use the shared clients for true and false assertions, aliases, explicit
and default messages, action success, unexpected exceptions, mismatched
codes, task success, rejection and failure before the first suspension.

### Files of assert

- `src/assert/strict.ts`
- `src/assert.ts`
