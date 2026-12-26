# node:crypto

The [common contract](https://github.com/tsoniclang/node-js/blob/main/docs/host/crypto.md)
defines the operations, options and errors. The provider is OpenSSL 3
on Linux and macOS. Load only libcrypto and only when needed.

## Owners

| Source | Responsibility |
| --- | --- |
| `src/crypto.ts` and `src/crypto/state.ts` | Common public classes, native handle declarations, typed options, lengths and state access. Pin both files from node-js. |
| `src/crypto/native.ts` | Supply widths and ownership for the private calls, convert the PEM string or byte input, and expose a generated key pair. |
| `src/crypto/native.mojo` and `native.rules.json` | Bind the native functions, implement digests, entropy, bounded integers and UUIDs, and submit jobs to the pool. |
| `src/crypto/state.mojo` and `state.rules.json` | Define the identity and lifetime of each context. |
| `src/crypto/algorithms.mojo` | Resolve digest names and list names the provider can fetch for digests and ciphers. |
| `src/crypto/hash.mojo` | Hash, HMAC and copies of hash state. |
| `src/crypto/transform.mojo` | Resolve cipher names and manage cipher and decipher state, padding, additional data and authentication tags. |
| `src/crypto/keys.mojo` | PEM keys, secret inputs, key metadata, generation and agreement. |
| `src/crypto/signing.mojo` | Signing and verification against a key, once or with incremental data. |
| `src/crypto/kdf.mojo` | Key derivation inputs, scrypt options and result lengths. |

Use the shared [provider operations](https://github.com/tsoniclang/globals-mojo/blob/main/docs/web/crypto.md)
in `material.mojo`, `handles.mojo`, `pkey.mojo`, `functions.mojo` and
`derivation.mojo`. Pin each from globals-mojo. The [shared system loader](https://github.com/tsoniclang/globals-mojo/blob/main/docs/design.md#openssl-loader)
opens libcrypto. The buffer helpers convert the named encodings.
Reject a NUL in an algorithm name before calling a C routine.

## Ownership and failure

Each mutable stream has a private context on the program thread.
Aliased handles refer to that context. A hash copy duplicates its
context. Finish once, invalidate as the contract requires and release
on every path including a failed finalization. A repeated HMAC digest
returns no bytes. The context keeps the provider alive until its last
call. The key owner frees an EVP key or wipes secret material once.

For authenticated decryption, accept a tag only after OpenSSL has
installed it on the live context. Require that tag before calling
the provider's final operation. A missing tag and a rejected tag
both report `Unsupported state or unable to authenticate data`.
Release the context on either failure. A later call cannot add
input, replace the tag or finish the same operation again.

The thread’s `CryptoState` keeps one lazy digest table from the shared
system loader. Hash, HMAC and signature contexts retain the table until
their own last call. A copied hash owns an independent EVP context and
shares the table. Context creation, updates and release use the saved
typed addresses. Workers load the functions they need themselves.

Use the OpenSSL 3 MAC interface for HMAC directly, passing the digest
name to the provider in its documented parameter array. An empty key
still supplies a non-null pointer with a zero length. The context
releases on initialization failure as well as at finalization or
abandonment. Accept the digest aliases the provider lists.

A synchronous operation borrows its byte spans. Asynchronous calls
move their inputs to one pool job. Parameter values are captured
before the first wait. Cancellation leaves the job responsible for
the context and the result. No borrowed address or callback leaves
the initiating thread.

OpenSSL performs digest, cipher, signature, key derivation, agreement
and equal-length comparison. Refuse unequal lengths before comparison.
Accept all uint32 random buffer sizes. Preserve
OpenSSL input widths. In particular, validate PBKDF2 result lengths
before allocating the output passed to a C int parameter. HKDF takes
an int for each input length and a size_t for its output. Its provider
owns the limit on the information string. Scrypt uses size_t lengths.
For random buffers and UUIDs, select the host operation at compile time.
`src/crypto/linux.mojo` retries getrandom on a short read or interruption.
`src/crypto/macos.mojo` calls arc4random_buf once for the whole span. Sample an integer range without modulo bias.
The UUID has version four and the standard variant. `CryptoState` refills a
block of 128 identifiers on demand. It consumes each set of 16 random
bytes only once and advances the cursor only after a successful refill.
This does not change the source or behavior of the other random calls.

Return false for a signature mismatch. Keep configuration errors and
authentication failures distinct. Reject a provider refusal for an
unknown digest as `ERR_CRYPTO_INVALID_DIGEST`. An invalid key or
unsupported operation fails at the call, or on the returned task for
asynchronous operations.

## Checks

Run all installed clients of node-js with optimization and with the
address checker. Check known vectors, empty input, offset slices,
digest aliases, independent hash copies, invalid names, repeated
finalization, key round trips and authentication failure. Verify a
cancelled derivation or key generation has one release path.

### Files of crypto

- `src/crypto.ts`
- `src/crypto/__init__.mojo`
- `src/crypto/algorithms.mojo`
- `src/crypto/derivation.mojo`
- `src/crypto/functions.mojo`
- `src/crypto/handles.mojo`
- `src/crypto/hash.mojo`
- `src/crypto/kdf.mojo`
- `src/crypto/keys.mojo`
- `src/crypto/material.mojo`
- `src/crypto/native.mojo`
- `src/crypto/linux.mojo`
- `src/crypto/macos.mojo`
- `src/crypto/native.rules.json`
- `src/crypto/native.ts`
- `src/crypto/pkey.mojo`
- `src/crypto/signing.mojo`
- `src/crypto/state.mojo`
- `src/crypto/state.rules.json`
- `src/crypto/state.ts`
- `src/crypto/transform.mojo`
