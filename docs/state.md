# State

Work is paused. This is the state of the branch `first-version`.

## What is there

| Module | Files | Tested |
| --- | --- | --- |
| `node:path` | `src/path.ts`, `src/path/parts.ts` | Tsonic code on Node with `tsonic-js`: the cases of node-js, and generated inputs against `path.posix` |
| rules of Windows for paths (internal) | `src/path/win32.ts`, `src/path/win32root.ts` | the same way, against `path.win32` |
| `node:os` | `src/os.ts`, `src/os.mojo` | Mojo program in `test/native/process.mojo` |
| `node:process` | `src/process.ts`, `src/process.mojo` | the same program |
| `node:fs` | `src/fs.ts`, `src/fs/stats.ts`, `src/fs.mojo`, `src/fsfile.mojo`, `src/fstree.mojo` | `test/native/fs.mojo` |
| `node:crypto` | `src/crypto.ts`, `src/crypto.mojo` | `test/native/crypto.mojo` |
| system errors | `src/syserror.mojo` | through the programs above |

## What is not tested

- `rmSync`, `removeEntry` and the removal of folder trees (`test/native/fsremove.mojo`) have never run. It runs only with `node test/run.mjs fsremove`.
- No module was built by the Mojo backend of Tsonic. That the declarations in the `.ts` files fit the functions of the `.mojo` files is not proved. The Mojo programs call the functions directly, and the Tsonic code was run on Node with stand-ins for the native files.

## What is missing

- `fs/promises`, `timers/promises` and `internal/wake` (`lld/tasks.md`).
- `child_process`, signals and `readline`: each needs its design first.
- `url`, `querystring`, `util`, `buffer`, `string_decoder`, `assert`, `perf_hooks`. Files that are written in the language alone are copied from node-js and not written here (`HLD.md`).
- The further functions of `fs` and `os` in the form that node-js is finishing.
- The network modules are written on the branch `network`.

## What comes next

1. `fs/promises` and `timers/promises` with `loop.work` and `loop.sleep`.
2. Take the final form of node-js from its branch `complete`: overloads in place of names such as `writeText`, rest inputs for `join` and `resolve`, `node:path/posix` and `node:path/win32`, and the copy list in `form.json`.
3. Build the library with the Mojo backend.

## Waiting

- Backend (tsonic-mojo): the runtime files `loop`, `pool` and `task`, and a build of libraries with native files.
- Codex (node-js): the declaration of `internal/wake`, the final form of the modules, and platform-free files for the classes that `src/fs.ts`, `src/fs/stats.ts` and `src/process.ts` write out now.
