# node:readline

The [common readline contract](https://github.com/tsoniclang/node-js/blob/main/docs/io/readline.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/readline` of node-js.

## State and input

Take the reference Tsonic files `src/readline.ts` and
`src/readline/{core,engine,handles,promises,state}.ts` wherever
their inputs are platform-independent. They own the prompt, question
queue, editing state, events and end conditions. `src/readline/platform.ts`
selects standard or supplied endpoints. Its native operations live in
`src/readline/platform.mojo` and `src/readline/platform.rules.json`.

Releasing a waiting task on Mojo runs its cleanup immediately.
Releasing an iterator pauses the reader. On JavaScript the owner
must call `pause()` to stop reading.

Read from the same source used by the stream layer. Split CR, LF and
CRLF incrementally, measuring the configured delay with a monotonic
clock. Complete a final nonempty line once at EOF. Preserve partial
UTF-8 across chunks. Keep byte offsets at character boundaries and
compute terminal columns independently of those offsets. A question
takes one answer. Detach its registration on answer, cancellation or
close, including the error exits. A callback ending its own question
remains alive until after the invocation.

## Native rules and proof

The owning loop serializes endpoints and callbacks. Clock reads and
inspection of buffered input are total. Device settings, input and
output can fail and preserve their code. Register only an owned wait
and cancel it on close. Use the existing tty owner for mode changes.
Test split CRLF, Unicode input, prompt text, history limits, callback
and task questions, early close, concurrent rejection and EOF.
