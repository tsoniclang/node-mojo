# node:util

The [common util contract](https://github.com/tsoniclang/node-js/blob/main/docs/host/util.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/util` of node-js.

## Tsonic operations

Pin `src/util.ts`, `src/util/args.ts`, `src/util/options.ts` and
`src/util/format.ts` from node-js. They own the public interface,
argument parsing, options and format placeholders. `src/util/platform.ts`
exports the codec, environment and terminal operations for this target. Keep
positionals in input order. Append values in order for `multiple` options,
otherwise keep the last. In strict mode reject a missing value at the
responsible argument. Only read the supplied argument list.
`src/util/env.ts` parses environment text directly into a fresh map.
Skip comments and empty lines, accept optional export, trim unquoted
values, keep quoted content across lines, expand backslash-n in double
quotes only and apply later keys last. Never mutate the host. Order the keys with the same
text comparison as the interface names in `node:os`, through
`src/text/order.ts`.
`src/util/terminal.ts` owns the terminal style names and matching open
and close sequences. Wrap named styles in order, closing in reverse,
regardless of the destination. A bad style gives ERR_INVALID_ARG_VALUE.
Use the same module for removing terminal control sequences.

## Text

Pin `src/text/codecs.ts` and its label, single-byte, UTF-8 and UTF-16 sources
from globals-mojo. Expose its encoder and result type directly.
`src/util/codec.ts` adapts the decoder options, final flush and Node
errors. Suppress an initial BOM unless asked to preserve it. Reject
ill-formed input only in fatal mode. Both counts from encodeInto are
UTF-8 byte counts. Write only complete characters to the caller’s span.

For the other labels accepted by Node, `src/util/labels.ts` maps
[Encoding Standard labels](https://encoding.spec.whatwg.org/encodings.json)
to the names that Node reports. The host ICU converter decides
the mapping of each older encoding. A converter retains a copy of the
thread’s ICU handle. `src/util/decoder.ts` and its Mojo companion own
the converter. It lives with its native handle,
preserves partial input between calls and resets after a flush or
error. Reading the canonical label never starts a second converter.
Unsupported labels fail at construction. This includes ISO-8859-16 and
x-user-defined on Mojo. A malformed sequence emits U+FFFD, or fails in
fatal mode. On failure discard any unfinished input before the next call.
Never retain a caller’s span.

## Inspection

`src/util/inspect.ts` receives a string, a byte slice or a number slice
and the selected options. Apply `maxStringLength` in UTF-16 units without
splitting a scalar. Quote and escape text, apply the array length
limits and color settings, then lay out the items within the break
length. For partial byte views the visible range alone determines the
displayed length. The input retains its order. `src/util/numbers.ts`
owns numeric separators. Parse all three numeric format fields with
`float64.parse` after trimming the text. For `%i` drop the fractional
part. A failed parse gives NaN. No operation
inspects an arbitrary object.

## Proof

Check quoted and escaped environment data, unrecognized and repeated
flags, missing values, ANSI styling, malformed text, BOM handling and
a destination too short for the next multibyte character.

### Files of util

- `src/util.ts`
- `src/util/__init__.mojo`
- `src/util/args.ts`
- `src/util/codec.ts`
- `src/util/decoder.mojo`
- `src/util/decoder.rules.json`
- `src/util/decoder.ts`
- `src/util/env.ts`
- `src/util/format.ts`
- `src/util/inspect.ts`
- `src/util/labels.ts`
- `src/util/numbers.ts`
- `src/util/options.ts`
- `src/util/platform.ts`
- `src/util/terminal.ts`
