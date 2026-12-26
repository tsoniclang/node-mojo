# node:string_decoder

The [common string_decoder contract](https://github.com/tsoniclang/node-js/blob/main/docs/io/string_decoder.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/string_decoder` of node-js.

## Decoding

`src/string_decoder.ts` supplies the constructors, writes and final reads.
Keep a private native decoder in `src/string_decoder.mojo` and its effects
in `src/string_decoder.rules.json`. Use the encoding names and aliases
of `src/buffer/encoding.ts`. Unknown names fail with ERR_UNKNOWN_ENCODING.
The default is UTF-8. The API accepts exactly the bytes of each supplied
slice. A call cannot keep that slice.

| Encoding | State between calls |
| --- | --- |
| UTF-8 | Retain only a possibly valid unfinished sequence, at most three bytes. Replace malformed complete sequences with U+FFFD. On end, replace an incomplete sequence and clear the state. |
| UTF-16LE and UCS-2 | Carry a trailing odd byte and a high surrogate awaiting a low surrogate. Produce supplementary characters when paired. A lone surrogate has no valid UTF-8 representation and gives U+FFFD. |
| Latin-1 and ASCII | Map a byte to its code point, masking bit 7 for ASCII. No remainder. |
| Hex | Two lowercase digits per byte. No remainder. |
| Base64 and base64url | Emit complete groups. Keep up to two bytes for the next call. Flush the last group once on end, with padding only for standard base64. |

For UTF-8 with no saved bytes, look at the last three bytes to locate
a possibly incomplete character. Unless this is the final slice, leave
that suffix for the next call. Validate the complete prefix once with
Mojo and build its string directly. Commit the suffix only when the
prefix passes. If validation fails or a previous fragment is waiting,
use the scalar path above so the same bytes still give the same
replacements. Exercise all split positions of two-, three- and
four-byte characters, malformed input in the middle, a fragment alone
and an empty slice between fragments.

End with input first consumes that input. End resets the decoder,
so a later write starts fresh. No input means no allocation of a
whole source copy. The decoder is mutable and used only on its
program thread. The Tsonic constructor rejects unknown names before native creation.
Native construction only stores the validated encoding and an empty carry buffer.
A write or end consumes bytes locally without a host call,
callback or exceptional path for malformed source text.

Use the shared [byte operations](buffer.md#native-text-primitives).
The returned byte count from `encode64` determines the Base64 remainder.
Store at most three pending bytes, and combine only those bytes with
the beginning of the next slice. An odd final UTF-16LE byte without its
other half gives no character. A complete, unpaired surrogate gives
U+FFFD. Decoder state belongs to a unique native owner. Its destructor
releases only private storage, with no calls into the program.

## Proof

Split valid multibyte text at each position, mix valid and invalid
sequences, end in the middle of a sequence, reuse after end and
compare all aliases. Test offset slices and base64 boundaries.

### Files of string_decoder

- `src/string_decoder.mojo`
- `src/string_decoder.rules.json`
- `src/string_decoder.ts`
