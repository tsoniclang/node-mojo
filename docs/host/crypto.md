# node:crypto

| Export | Where | Way |
| --- | --- | --- |
| `hash` | `crypto.ts`, `crypto/__init__.mojo` | resolve the algorithm through OpenSSL. Refuse an embedded NUL before lookup. `EVP_Digest` of `libcrypto.so.3`, hex in small letters. A text is hashed as its UTF-8 bytes without a copy. |
| `randomBytes` | `crypto/__init__.mojo` | `getrandom`, repeated until the count is filled. The count is uint32. Chunk only for a system call limit. |
| `randomUUID` | `crypto/__init__.mojo` | 16 bytes of `getrandom` with version 4 and the variant, as 8-4-4-4-12 |

`libcrypto` is loaded with `dlopen` at the call, with `RTLD_NODELETE`, so it stays loaded and a later call finds it at once. The build of the program needs no option and no library to link. An unknown digest or one the installed library refuses, such as MD5 under FIPS, reports `ERR_CRYPTO_INVALID_DIGEST`. A missing library or symbol reports the specific dependency. `getrandom` is the random source of the kernel; no library is needed for it.

The shared hexadecimal writer of `src/text/bytes.mojo` supplies
digest and UUID output without an intermediate text conversion.

## Native rules

`digestText` and `digestBytes` use the thread-safe loader and digest
library with a local result buffer. `randomList` and `uuidText` fill their
own result from the kernel. Each can therefore run on any thread. Loading,
digest and entropy operations can fail and propagate their error. No call
retains a loan or calls the program.

## Contexts and keys

Only OpenSSL 3 supplies the cryptographic algorithms. The shared
`network/openssl.mojo` loader owns the symbol lookup. `src/crypto/handles.ts`
declares private handles. `src/crypto/handles.mojo` and its rules file
manage EVP contexts, key references and their finalizers.
`src/crypto/__init__.mojo` supplies the platform functions called by
`src/crypto.ts` under `src/crypto.rules.json`. Incremental operations
use one native context per live object. Finish, invalidate and release
the context once, including a failed finalization. Enforce the key type
and usage through the EVP API. Keep authentication failure distinct
from a rejected configuration and a signature mismatch.

Use the provider's native key, MAC, cipher, signing and derivation
operations. The library handles typed options, byte movement and
result conversion only. An asynchronous operation owns the necessary
bytes and key references on the pool. No borrowed address or callback
leaves the originating loop. A mutable logical context stays on its
owner's thread. Immutable snapshots and status queries need no new
load. Library operations can fail and report the relevant code.

Test installed round trips, digest aliases, invalid names, offset
slices, shared handles, error after finalization, verification failure
and native size limits. Keep the same test vectors on every platform.

### Files of crypto

- `src/crypto/__init__.mojo`
- `src/crypto.rules.json`
- `src/crypto.ts`
