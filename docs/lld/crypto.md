# node:crypto

| Export | Where | Way |
| --- | --- | --- |
| `hash` | `crypto.ts`, `crypto.mojo` | the algorithm is checked in `crypto.ts`. `EVP_Digest` of `libcrypto.so.3`, hex in small letters. A text is hashed as its UTF-8 bytes without a copy. |
| `randomBytes` | `crypto.mojo` | `getrandom`, repeated until the count is filled. The count is checked in `crypto.ts`. |
| `randomUUID` | `crypto.mojo` | 16 bytes of `getrandom` with version 4 and the variant, as 8-4-4-4-12 |

`libcrypto` is loaded with `dlopen` at the call, with `RTLD_NODELETE`, so it stays loaded and a later call finds it at once. The build of the program needs no option and no library to link. An algorithm that the installed library refuses, as MD5 under FIPS, is an error. `getrandom` is the random source of the kernel; no library is needed for it.

## Native rules

`digestText` and `digestBytes` use the thread-safe loader and digest
library with a local result buffer. `randomList` and `uuidText` fill their
own result from the kernel. Each can therefore run on any thread. Loading,
digest and entropy operations can fail and propagate their error. No call
retains a loan or calls the program.
