# node:buffer

The [common buffer contract](https://github.com/tsoniclang/node-js/blob/main/docs/io/buffer.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/buffer` of node-js.

## Byte conversions

Pin `src/buffer.ts` and `src/buffer/encoding.ts`. Array allocation, slice
copy, comparison, concatenation, bounds and label normalization stay
there. Supply `src/buffer.mojo` and `src/buffer.rules.json`. The following
operations use read-only input for one call and newly owned results.

| Operation | Behavior |
| --- | --- |
| byteLengthText | Count UTF-8 bytes directly, encoded bytes for single byte and explicit UTF-16 encodings, pairs of hex digits, or base64 groups adjusted for terminal padding. An unrecognized label selects the UTF-8 byte count. |
| encodeText | UTF-8 uses the string's bytes. UTF-16LE uses low byte first and surrogate pairs for supplementary characters. Latin-1 and ASCII use the low byte of each UTF-16 code unit. Decode complete hexadecimal pairs through the first invalid pair. Accept both base64 alphabets and whitespace, and stop at padding. |
| transcodeBytes | Normalize the two character encodings. Convert through code points without a retained intermediate byte array. Apply replacement on malformed input and substitution for an unrepresentable target character as specified by the reference. Reject unsupported conversions. |
| isAsciiBytes, isUtf8Bytes | Validate the actual span, including its offset. UTF-8 rejects overlong encodings, surrogate ranges, incomplete sequences and values above U+10FFFF. |
| maxLengthNative, stringMaxLengthNative | Return the limits of the native count and string types. Buffer allocation also enforces the Tsonic count limit. |

No platform state or callbacks. These functions can run on any thread.
Length queries, validation and constant reads give values on every input.
Bad encodings, conversions and oversized allocations report their
documented errors. The native file never calls the Node executable.

## Checks

Use empty and offset slices, overlong and incomplete UTF-8, code points
outside the BMP, unpadded base64url, invalid hex, all aliases and an
unknown encoding. Compare byte lengths, bytes and character replacements
with Node. Compare subslice validation and encoding against handwritten
Mojo with identical storage.
