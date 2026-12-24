# node:process

| Export | Where | Way |
| --- | --- | --- |
| `WriteStream.write` | `process.mojo` | `write(2)` to the descriptor 1 or 2 until all bytes are out. `EINTR` is repeated; `EAGAIN` waits with `poll`. No buffer in the program, so nothing is lost at `exit`. |
| `argv` | `process.mojo` | `std.sys.argv()`, with the program twice at the front |
| `cwd` | `process.mojo` | `getcwd` with a block that the C library makes; it is freed after the copy |
| `env` | `process.mojo` | `getenv`; a missing variable is `null`, an empty one is an empty text |
| `exit` | `process.ts`, `process.mojo` | only on the first thread (`gettid() == getpid()`), else `ERR_WORKER_UNSUPPORTED_OPERATION`. Then `exit` of the C library. |
| `pid` | `process.mojo` | `getpid` |
| `platform` | `process.ts` | `"linux"` |
| `stdout`, `stderr` | `process.ts` | a new `WriteStream`, which only says which of the two it is |
