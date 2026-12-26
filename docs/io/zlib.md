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
| `src/streams/{input,compression,brotli}.mojo` | Input position, DEFLATE and Brotli decoding from [globals-mojo](https://github.com/tsoniclang/globals-mojo/blob/main/docs/web/streams.md). |
| `src/zlib/brotli.mojo`, `src/zlib/zstd.mojo` | Brotli encoding and both directions of Zstandard. |
| `src/zlib/crc32.mojo` | Slicing by eight with the supplied seed and exact byte span. |

Load the [system libraries](../design.md#5-native-dependencies) on first
use with `RTLD.NOW | RTLD.NODELETE`. Each context owns its handle
through the final call. The library stays mapped between operations,
including Brotli encoding and both directions of Zstandard.
Use the names in `src/system/libraries.mojo` both to load and to report
the missing library on either host.
Keep the target's integer widths for levels, flags, counts and results. Select
the window for gzip, zlib, raw DEFLATE or automatic unzip and install
the supplied dictionary in the codec that consumes it. There is no
compression work on import.

Brotli stops after one complete stream. For Zstandard, check the next
four bytes for a normal or skippable frame, even across input chunks.
Ignore unrecognized trailing bytes for both formats. A recognized
frame must still pass the decoder checks and finish before EOF.

## Calls and lifetime

A synchronous call borrows its input and dictionary only through the
call. A task takes its own byte arrays before the first wait. Its
`loop.work` job owns the context until the result is ready. A failed
job fails the task. Dropping the task leaves the job responsible for
its context, input and any unclaimed result.

Accept every nonnegative int64 value of `maxOutputLength`. A result
must also fit the declared list type. Check both bounds before appending each block to a complete
result. Like Node, a transform does not impose that cumulative limit
on a stream. The transform queues a chunk when its output queue is empty or
below the default byte high-water mark. One chunk can take it over the mark.

A transform has one incremental codec. The writable end serializes
writes and the final flush. For each input, the codec moves into
`loop.work` with the bytes. The job returns the codec and its output.
Queue chunks in order and wait for room before adding another.
A chunk returned by `step` requires another pull. Repeat only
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

## Comparison with Node and system zlib

These measurements use three round trips of 100,000,000 bytes on
Linux x86-64 and report median milliseconds. Gzip uses level 6. The stream clients write 64 KiB at
a time and collect the output. Check every expansion against the original input.
The pattern uses the low byte of `i * 37 + (i >> 12)` at index `i`.
The binary input starts at the first byte of the Node 26.13.1 executable.

| Input | Implementation | Gzip | Gunzip | Stream gzip | Stream gunzip |
| --- | --- | ---: | ---: | ---: | ---: |
| Pattern | C, system zlib 1.3.1 | 321 | 60 | — | — |
| Pattern | Mojo 1.3.0, system zlib 1.3.1 | 319 | 91 | 351 | 94 |
| Pattern | Node 26.13.1, zlib 1.3.2.1-motley-456ae73 | 247 | 80 | 287 | 151 |
| Binary | C, system zlib 1.3.1 | 2755 | 264 | — | — |
| Binary | Mojo 1.3.0, system zlib 1.3.1 | 2761 | 340 | 2862 | 406 |
| Binary | Node 26.13.1, zlib 1.3.2.1-motley-456ae73 | 1629 | 207 | 1735 | 302 |

The C control passed each entire input to the same library in a single
call. It knew the expanded length in advance. The Mojo adapter grows
the result while reading, without trusting an input length hint.
Node bundles a different zlib implementation. Both system paths produced
36,930,934 bytes for the binary. Node produced 37,655,643.

On the pattern, the CRC-32 implementation took 41 ms against 19 ms
for system zlib. Both gave the same checksum for each of three seeds.

### Files of zlib

- `src/zlib.ts`
- `src/zlib/__init__.mojo`
- `src/zlib/brotli.mojo`
- `src/zlib/codec.mojo`
- `src/zlib/crc32.mojo`
- `src/zlib/native.mojo`
- `src/zlib/native.rules.json`
- `src/zlib/native.ts`
- `src/zlib/options.ts`
- `src/zlib/stream.ts`
- `src/zlib/zstd.mojo`
