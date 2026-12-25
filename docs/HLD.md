# High-level design of node-mojo

`node-mojo` supplies the installed library `node:` on Linux x86-64 with Mojo 1.3.0.
Programs import the same names as on JavaScript.

## 1. Public contract

[The node-js design](https://github.com/tsoniclang/node-js/blob/main/docs/design.md)
defines the common rules and intentional differences from Node. Its
[scope](https://github.com/tsoniclang/node-js/blob/main/docs/scope.md)
and linked scope pages define the modules, exports and complete signatures.
The results, limits, failure points, ownership and aliases of those operations
apply here too. Linux supplies details the contract leaves open, such as error
text after a code. Only an operation impossible on this platform can be
absent from the completed library. The scope must identify it and give the
reason. An import then gets the ordinary missing-export diagnostic.

## 2. Shared files

`form.json` records a source commit and paths. `scripts/take-form.mjs` takes
the files from `FORM_SOURCE` or the sibling node-js checkout. `test/form.mjs`
checks bytes against that commit. A change to portable Tsonic or a shared
declaration file belongs in node-js. Each implementing group takes the files
it uses, including the portable sources in section 9 of the node-js design.
For example, `fs/stats.ts` owns the value classes and the conversion from
Linux stat fields belongs in a different, private file. `path/parts.ts` in
the shared form owns ParsedPath. Local lexical helpers need a private path
distinct from that file. The byte check alone proves no public signature.

## 3. Layers

- Tsonic owns exports, classes, validation, ordinary algorithms and the
  contracts for resources and asynchronous operations.
- Native files supply platform calls and loops over system operations.
  They use Mojo's standard library where its results meet the contract.
  File operations use libc through `std.ffi.external_call` because callers
  need the system error code. Digests use `libcrypto.so.3`.
- The [target's library design](https://github.com/tsoniclang/tsonic-mojo/blob/main/docs/design/lld/06-libraries.md)
  governs native declarations and package discovery. The build links the
  source directory once under `tsonic_native/<package>`. The root and each
  folder of native modules have `__init__.mojo`. Imports are relative.
  Each external declaration has its implementation in the matching module
  and its facts in the adjacent rules file. Overloads share a name.

## 4. Directories

The tree lists the current groups and the package layout for phase A.
[Implementation status](state.md) identifies the gaps.

    tsonic.json                 node:, target mojo and private helpers
    package.json                @tsonic/node-mojo
    form.json
    scripts/take-form.mjs
    docs/
        HLD.md, state.md
        lld/
            path.md, os.md, process.md, fs.md, crypto.md, tasks.md
    src/
        __init__.mojo           package root
        path.ts                 Linux paths
        path/parts.ts           shared path operations
        path/posix.ts           POSIX surface
        path/win32.ts           Windows surface
        path/win32root.ts       drive and share roots
        os.ts, os.mojo, os.rules.json
        process.ts, process.mojo, process.rules.json
        fs.ts, fs.rules.json
        fs/__init__.mojo        native fs when fs/promises is present
        fs/promises.ts, fs/promises.mojo, fs/promises.rules.json
        fs/stats.ts             file metadata
        crypto.ts, crypto.mojo, crypto.rules.json
        syserror.mojo           errno, C strings and failures
        fsfile.mojo             whole-file operations
        fstree.mojo             directory operations and tree removal
    test/
        form.mjs
        run.mjs                 native test runner
        native/<module>.mojo    native clients
        native/fsremove.mojo    isolated tree-removal test
        native/check.mojo       shared test operations
        language.mjs            Tsonic tests with Node stand-ins
        language/<module>.mjs   stand-ins
        paths.mjs               comparisons with Node for both path syntaxes

## 5. Resources and errors

- The operation that acquires a temporary descriptor, directory stream or
  allocation releases it once on every exit. An operation returning a handle
  transfers that responsibility to its documented owner. Shared process
  streams stay open when a wrapper closes.
- System errors use `CODE: text` with the call and path where applicable.
  `strerrorname_np` gives the name for `errno`. Read the code before cleanup.
  [Writes](lld/process.md) report EPIPE on a closed pipe or socket.
- A path or name containing U+0000 fails with `ERR_INVALID_ARG_VALUE` before
  it reaches C. `existsSync` returns false for any such failure. Invalid
  UTF-8 bytes from the system become U+FFFD.
- A synchronous call may block. A task delivers even validation failures in
  the task and uses [the target loop](lld/tasks.md) to wait. A native state
  is a `Defaultable` struct in the native module. The backend supplies it
  by mutable reference after the optional loop and before declared arguments.
  Each thread gets one instance per struct on first use, released with its loop.
- Each operation states its thread rule. Process exit belongs to the program
  thread. Sharing an endpoint does not grant permission to invoke a callback
  on a different thread.

## 6. Coverage

[State](state.md) lists the tested subset. A scheduled module is a work item,
not an approved platform omission.

| Phase | Modules |
| --- | --- |
| A | Complete the partial `fs`, `path`, `process`, `os` groups, including `fs/promises`, `path/posix` and `path/win32`. Add `console` and `url`. |
| B | Complete `crypto`. Add `assert`, `assert/strict`, `buffer`, `child_process`, `events`, `perf_hooks`, `querystring`, `readline`, `readline/promises`, `stream`, `stream/consumers`, `stream/promises`, `string_decoder`, `timers`, `timers/promises`, `tty`, `util`, `worker_threads` and `zlib`. |
| B network | Add `dgram`, `dns`, `dns/promises`, `net`, `http`, `http2`, `https` and `tls`. |

## 7. Tests

The phase A integration plan uses the single set of clients and fixtures
under node-js `contract/cases`. Each runner installs its own target library
and compiles that client unchanged. Compare both checked scopes in both
directions, including each overload, using the public-form rules of Tsonic
part 13. Compare Node behavior directly where applicable. Phase C requires
every module to pass these shared cases. Native clients and stand-ins
remain focused probes. They cannot establish that the linked program runs.
