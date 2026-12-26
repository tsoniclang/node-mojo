# node:zlib

The [common contract](https://github.com/tsoniclang/node-js/blob/main/docs/io/zlib.md)
defines the options, results and errors. The seven clients in
`contract/cases/zlib` of node-js run against the installed Mojo package.

## Owners

| Source | Responsibility |
| --- | --- |
| `src/zlib.ts`, `src/zlib/options.ts` | Public operations, option checking and the private record of numeric options. Both files come from node-js. |
| `src/zlib/native.ts` | Convert the record once to the native configuration. Select a synchronous call, task or transform. |
| `src/zlib/stream.ts` | One source and sink for the existing `Transform` and `Duplex` of [node:stream](stream.md). |
| `src/zlib/native.mojo` and `native.rules.json` | The native declarations and the transfers into worker jobs. |
| `src/zlib/codec.mojo` | Select one incremental codec. Check the output limit before each append. |
| `src/streams/{input,compression,brotli}.mojo` | Input storage, DEFLATE and Brotli decoding from [globals-mojo](https://github.com/tsoniclang/globals-mojo/blob/main/docs/web/streams.md). |
| `src/zlib/brotli.mojo`, `src/zlib/zstd.mojo` | Brotli encoding and both directions of Zstandard. |
| `src/zlib/crc32.mojo` | Slicing by eight with the supplied seed and exact byte span. |

Load the [system libraries](../design.md#5-native-dependencies) on first
use. Each context owns its library through the final call. Keep the
target's integer widths for levels, flags, counts and results. Select
the window for gzip, zlib, raw DEFLATE or automatic unzip and install
the supplied dictionary in the codec that consumes it. There is no
compression work on import.

## Calls and lifetime

A synchronous call borrows its input and dictionary only through the
call. A task takes its own byte arrays before the first wait. Its
`loop.work` job owns the context until the result is ready. A failed
job fails the task. Dropping the task leaves the job responsible for
its context, input and any unclaimed result.

A transform has one incremental codec. The writable end serializes
writes and the final flush. For each input, the codec moves into
`loop.work` with the bytes. The job returns the codec and its output.
Drain the output in order under the stream's backpressure before
accepting more. A full buffer requires another pull. Repeat only
after progress or a new input. The final flush runs once after all
prior writes. A new input cannot race with finalization. The public
Transform has no parameter change or reset operation. Reset for a
new gzip member belongs to the active job. Close wakes both ends,
destroys an idle codec and discards any late result. During a job
only that job or its returned value can destroy the codec. Failure
also ends it once and reaches pending reads and writes.

## Checks

Check empty, truncated and corrupted input, trailing members, dictionaries,
offset slices, preferred chunk sizes, flush modes, limits and interrupted
operations. Check destruction during a write as well as after completion.
Compare gzip at level 6 and decompression for 100 MB against Node, both
as complete calls and through a stream. Check the bytes on every round trip.

## CRC-32

This infallible operation needs no optional library. Generate the
reflected IEEE polynomial tables at compile time. Complement the
initial accumulator, fold groups of eight bytes in order, handle
remaining bytes singly and complement the final value. Do not assume
alignment or read beyond the input span. All state is local to the
call and may be used on any thread. Check known vectors, empty input,
a nonzero initial value, incremental calls and every length from
zero through 64 at each alignment. Compare both result and speed
against the system zlib implementation.
