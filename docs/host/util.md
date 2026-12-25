# node:util

The [common util contract](https://github.com/tsoniclang/node-js/blob/main/docs/host/util.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/util` of node-js.

## Tsonic operations

Pin `src/util/args.ts` and reuse the portable formatting decisions of
`src/util/format.ts`. `src/util.ts` exposes command arguments, environment
parsing, formatting and text codecs. Preserve token positions and repeated
flags in input order. Reject a missing value at the argument responsible,
without consulting the process unless the public default asks for it.
`src/util/env.ts` parses environment text directly into a fresh map.
Skip comments and empty lines, accept optional export, trim unquoted
values, keep quoted content across lines, expand backslash-n in double
quotes only and apply later keys last. Never mutate the host.
`src/util/terminal.ts` owns the terminal style names and matching open
and close sequences. Wrap named styles in order, closing in reverse,
regardless of the destination. A bad style gives ERR_INVALID_ARG_VALUE.
Use the same module for removing terminal control sequences.

## Platform text

`src/util.mojo` and `src/util.rules.json` implement the text operations.
Use the same incremental decoder as js: for the same Encoding Standard
labels. A decoder holds the label, fatal and BOM options and pending
bytes. Unknown labels fail at construction. Suppress an initial BOM
unless asked to preserve it. Honor stream continuation, reject malformed
input only in fatal mode and flush on final input. Encode UTF-8 directly.
For encodeInto write only complete characters to the supplied span.
Both source and destination counts refer to UTF-8 bytes.

Stateless conversion uses call-local storage and can run on any thread.
The mutable decoder belongs to its constructing thread. Reading stored
options is total. Construction and decoding report label, missing ICU
or conversion failures. Never retain a destination pointer.

## Proof

Check quoted and escaped environment data, unrecognized and repeated
flags, missing values, ANSI styling, malformed text, BOM handling and
a destination too short for the next multibyte character.
