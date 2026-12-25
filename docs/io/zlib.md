# node:zlib

The [common zlib contract](https://github.com/tsoniclang/node-js/blob/main/docs/io/zlib.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/zlib` of node-js.

## Native codecs

`src/zlib.ts` owns algorithm selection, option defaults and validation.
`src/zlib/__init__.mojo` and `src/zlib.rules.json` dispatch the native
operations. Separate `src/zlib/deflate.mojo`, `src/zlib/brotli.mojo` and
`src/zlib/zstd.mojo` bind the [system codecs](../design.md#5-native-dependencies).
Always use the codec that owns the format.

| Requested format | API |
| --- | --- |
| gzip, zlib, raw DEFLATE | deflateInit2_ and inflateInit2_ with their respective window flags, matching dictionary and end operations |
| Automatic unzip | inflate with automatic zlib or gzip header detection |
| Brotli | BrotliEncoderCompressStream and BrotliDecoderDecompressStream with per-instance parameter settings |
| Zstandard | ZSTD_compressStream2 and ZSTD_decompressStream with explicit contexts |
| CRC-32 | `src/zlib/crc32.mojo` with the supplied starting value and exact byte span |

Use one state per stream. Preserve unread input and unconsumed output
across calls. Track progress before repeating. A complete flush drains
the codec once. Close releases a context even after a failed flush.
Grow output only as needed. Respect the requested maximum and owner
count type. Pass integers directly to each native call.

## Native rules and proof

A synchronous operation reads the supplied span only until return.
Use loop.work for a complete waiting operation with owned source and
dictionary. Stream backpressure uses the byte stream service. A state
is never active on two threads. Configuration, missing libraries, invalid
compressed input, unsupported parameters and limit errors reach the
appropriate immediate or task path. Destroying a valid context and
reading the stream end flag have no error result.

Check empty data, corrupted and truncated input, trailing members,
dictionaries, offset slices and stream chunk boundaries. Compare
decompressed bytes, expected checksums, flush, failed completion,
limits and release after cancellation.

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
