# node:buffer

The [common buffer contract](https://github.com/tsoniclang/node-js/blob/main/docs/io/buffer.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/buffer` of node-js.

## Byte conversions

Pin `src/buffer.ts` and `src/buffer/encoding.ts`. Array allocation, slice
copy with list spread, comparison, allocation limits and label
normalization stay there. For concatenation pin `src/text/join.ts`,
`src/text/join.mojo` and `src/text/join.rules.json` from globals-mojo.
The native operation joinBytes takes a borrowed slice of byte lists
and validates its total against 4,294,967,295 before allocating once.
It can fail with ERR_OUT_OF_RANGE. Copy each span into the result in
order. No state, thread restriction or retained loans. Supply `src/buffer.mojo` and `src/buffer.rules.json`. The following
operations use read-only input for one call and newly owned results.

| Operation | Behavior |
| --- | --- |
| byteLengthText | Count UTF-8 bytes directly, encoded bytes for single byte and explicit UTF-16 encodings, pairs of hex digits, or base64 groups adjusted for terminal padding. An unrecognized label selects the UTF-8 byte count. |
| encodeText | UTF-8 uses the string's bytes. UTF-16LE uses low byte first and surrogate pairs for supplementary characters. Latin-1 and ASCII use the low byte of each Unicode scalar. Decode complete hexadecimal pairs through the first invalid pair. Accept both base64 alphabets and whitespace, and stop at padding. |
| transcodeBytes | Normalize the two character encodings. Convert through code points without a retained intermediate byte array. Apply replacement on malformed input and substitution for an unrepresentable target character as specified by the reference. Reject unsupported conversions. |
| isAsciiBytes, isUtf8Bytes | Validate the actual span, including its offset. UTF-8 rejects overlong encodings, surrogate ranges, incomplete sequences and values above U+10FFFF. |
| maxLengthNative, stringMaxLengthNative | Return the limits of the native count and string types. Buffer allocation also enforces the Tsonic count limit. |

No platform state or callbacks. These functions can run on any thread.
Length queries, validation and constant reads give values on every input.
Bad encodings, conversions and oversized allocations report their
documented errors. The native file never calls the Node executable.

## Native text primitives

`src/text/__init__.mojo` establishes the package. Share the byte operations
in `src/text/bytes.mojo` with the incremental decoder. One UTF-8 reader
validates sequences and distinguishes incomplete input from malformed
input. One UTF-16LE reader handles pairs. The caller chooses strict
failure or replacement. The same file owns UTF-8 output and lowercase
hexadecimal output, also used by crypto.

Pin `src/text/base64.mojo` from globals-mojo. Its `decode_buffer`
accepts both alphabets in the same input, ignores non-alphabet bytes
and stops at the first padding byte. `encode64` writes whole groups
directly into the incremental decoder's result and returns the number
of input bytes consumed. It adds padding only for standard Base64 at
the end. Neither operation retains a loan or has a fallible host call.

Buffer.byteLength uses the source byte count for hex and base64 and
subtracts up to two trailing padding characters before counting base64
groups. Actual decoding accepts whitespace and stops at padding or an
invalid hex pair. Raw transcode labels keep their own platform errors.
A malformed UTF-8 to UTF-16LE or UTF-16LE to UTF-8 conversion reports
U_INVALID_CHAR_FOUND. Other conversions use replacement or a question
mark for an unavailable target character. A Latin-1 or ASCII byte
expands directly into UTF-16LE. Check malformed sequences and incomplete
pairs with the Node 26.13.1 controls.

## Checks

Use empty and offset slices, overlong and incomplete UTF-8, code points
outside the BMP, unpadded base64url, invalid hex, all aliases and an
unknown encoding. Compare byte lengths, bytes and character replacements
with Node. Compare subslice validation and encoding against handwritten
Mojo with identical storage.

`test/native/codecs.mojo` checks separate vectors for each encoding and
the expected results of recoverable conversions. Check each split of
the input in the incremental decoder, including a split inside a pair.
The platform client checks the low byte of a supplementary character
and the complete pair for an explicit UTF-16LE encoding.

### Files of buffer

- `src/buffer/encoding.ts`
- `src/buffer.mojo`
- `src/buffer.rules.json`
- `src/buffer.ts`
