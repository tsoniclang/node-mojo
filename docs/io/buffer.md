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
| byteLengthText | Count UTF-8 bytes by default, including for unknown labels. Count the requested units for single-byte and UTF-16LE encodings. Divide the input byte count by two for hex. For Base64 remove up to two terminal padding bytes, then multiply the remaining byte count by three and divide by four. Round both divisions down. |
| encodeText | UTF-8 uses the string's bytes. UTF-16LE uses low byte first and surrogate pairs for supplementary characters. Latin-1 and ASCII use the low byte of each Unicode scalar. Decode complete hexadecimal pairs through the first invalid pair. Accept both base64 alphabets and whitespace, and stop at padding. |
| transcodeBytes | Return an empty result for empty input. Otherwise normalize both character encodings, reject unsupported conversions and write each converted scalar directly to the output. |
| isAsciiBytes, isUtf8Bytes | Validate the actual span, including its offset. UTF-8 rejects overlong encodings, surrogate ranges, incomplete sequences and values above U+10FFFF. |
| maxLengthNative, stringMaxLengthNative | Return 4,294,967,295 as `uint64` and `uint32` respectively. The array count is limited to `uint32`. |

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

Malformed UTF-8 converted to UTF-16LE and unpaired UTF-16LE surrogates
converted to UTF-8 raise `U_INVALID_CHAR_FOUND`. In other conversions use
the replacement character for malformed text and `?` for an unavailable
target character. Expand Latin-1 and ASCII bytes directly into UTF-16LE.

A trailing odd UTF-16LE byte becomes U+FFFD in UTF-16LE output. For
UTF-8 output it raises `U_INVALID_CHAR_FOUND` if it is the only byte.
Otherwise discard it. Check malformed sequences and incomplete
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
