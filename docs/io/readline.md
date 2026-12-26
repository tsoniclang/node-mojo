# node:readline

The [common readline contract](https://github.com/tsoniclang/node-js/blob/main/docs/io/readline.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/readline` of node-js.

## State and input

Pin `src/readline.ts` and
`src/readline/{core,engine,handles,promises,state}.ts` from node-js.
The handle factory passes the supplied input and optional output to
the reader. `src/readline/platform.ts` constructs the editor, schedules
answers and routes task errors. Its native adapter uses
`src/readline/platform.mojo` and `src/readline/platform.rules.json`.

Releasing a waiting task on Mojo runs its cleanup immediately.
Releasing an iterator pauses the reader. On JavaScript the owner
must call `pause()` to stop reading.

Read from the same source used by the stream layer. Split CR, LF and
CRLF incrementally, measuring the configured delay with a monotonic
clock. Complete a final nonempty line once at EOF. Preserve partial
UTF-8 across chunks. Keep byte offsets at character boundaries and
compute terminal columns independently of those offsets. A question
takes one answer. Remove its request on answer, cancellation or
close, including the error exits. A callback ending its own question
remains alive until after the invocation.

The source owner in `src/readline/input.ts` holds the active pump task.
Pause, close and destruction end that task on Mojo. The pump and its
delivery queue are shared with JavaScript, where an in-flight read can
finish after pause and the owner must wait for resume before delivery.

## Bounded line input

The reader owns one queue of completed lines. Append the lines from
each editor operation in order. Give each line to exactly one consumer.
Waiting questions take one line each in order of arrival, ahead of the
single sequence. Keep extra lines between questions, including awaited
questions for which Node can lose a second line from the same chunk.
Stopping the sequence leaves unconsumed lines for the next consumer.
At EOF, error or explicit close, deliver queued lines first. An unanswered
task fails with the input error or `ERR_USE_AFTER_CLOSE`. Drop unanswered
callbacks without invoking them. The sequence ends at EOF and propagates
an input or explicit close error.

At 1,024 queued lines, stop requesting input until the queue falls
below that mark. The last read can supply more than the remaining space.
Direct calls to `write` stay synchronous. Use separate single-waiter
signals for the pump and the sequence. Cancelled questions leave the
queue of waiting requests. Check nested and awaited questions, then
iteration, with and without a final LF. Check a slow consumer stopping
at ten lines and a full drain through repeated stops.

In plain input search the decoded UTF-8 bytes for CR and LF. Neither
occurs inside a multibyte character. Append intervening ranges together
and keep only the unfinished line between reads. Terminal editing still
uses individual scalars.

For the native delimiter search keep one cursor for LF and one for
CR. Only search again for a delimiter just passed. On Linux x86-64, Mojo 1.3.0
at -O3 read a million 80-byte lines in 0.17 seconds for ASCII and for
mixed UTF-8. The scalar delimiter scan with the same decoder took 0.21
seconds for both. Both builds counted lines and UTF-8 bytes, including
line feeds. These are single-run measurements.

Counting lines alone on the same million ASCII lines, the best of
five runs took 0.150 seconds with direct reads from the queue and
0.162 seconds when the sequence took a batch at a time.

## Private editor

Pass one settings record to the editor factory. Initialize the prompt,
terminal and delay settings, then configure history before reading any
input. The editor owns the incremental decoder from string_decoder, a
line with a cursor at a scalar boundary, a history of nonempty lines,
the pending display text and the time of the last carriage return.
A read transfers a completed byte list to the decoder or supplies null
at EOF. The existing event delivery owner observes pending prompt
writes. Let them finish on close while reporting unrelated errors.
For terminal input keep the scalars before and after the cursor in two
stacks. `src/readline/edit.mojo` uses `wcwidth` in the thread-local
C.UTF-8 locale when available and otherwise in the current locale.
Select `LC_CTYPE_MASK` for `newlocale` (1 on Linux, 2 on macOS).
Restore the prior locale after each switch. Count an unknown width as one.
Store escape sequences between reads. Discard incomplete escape sequences
at EOF. History navigation preserves the unfinished input.
Use the existing timer queue for deferred answers and the events
error route for uncaught failures. Neither the editor nor a native
callback retains the source or sink.

## Native rules and proof

The owning loop serializes endpoints and callbacks. Clock reads and
inspection of buffered input are total. A stream read or write can
fail with its own error code. Cancel the pending read on close.
The terminal option enables editing. It leaves tty mode unchanged.
The Mojo clients `test/platform/readline-cancel.ts` and
`test/platform/readline-restart.ts` check the immediate release of
an unanswered question and an unused iterator respectively.
Test split CRLF, Unicode input, prompt text, history limits, callback
and task questions, early close, concurrent rejection and EOF.

### Files of readline

- `src/readline.ts`
- `src/readline/__init__.mojo`
- `src/readline/core.ts`
- `src/readline/edit.mojo`
- `src/readline/engine.ts`
- `src/readline/handles.ts`
- `src/readline/input.ts`
- `src/readline/platform.mojo`, `src/readline/platform.rules.json`, `src/readline/platform.ts`
- `src/readline/promises.ts`
- `src/readline/state.ts`
