# Implementation status

[Coverage and phases](HLD.md#6-coverage) defines the remaining groups.

| Group | Available evidence |
| --- | --- |
| Paths | The Tsonic implementation has Linux paths and private Windows helpers. The standalone language harness compares them with Node on both syntaxes. |
| Process and OS | The basic calls have a native client in `test/native/process.mojo`. |
| Files | Synchronous calls have a native client in `test/native/fs.mojo`. Tree removal has a separate opt-in fixture in `test/native/fsremove.mojo`. |
| Crypto | The one-shot digest and random operations have a client in `test/native/crypto.mojo`. |

## Open work

- Phase A packages the native files for the Mojo backend. The source has
  `fs.mojo` and no package initializer. The standalone runner flattens paths.
  The linked build requires the directory layout in the HLD.
- The copy list is empty. Phase A refreshes the pinned source, copies shared
  classes and moves local helpers away from shared paths. The current code
  places Stats and options in `fs.ts` and the stat conversion in `fs/stats.ts`.
- Phase A covers the remaining path modules and rest inputs, process and OS
  operations, EPIPE handling and the missing file operations including the
  result of recursive mkdir, byte append and promise forms. Handles and
  watchers depend on the shared stream and event work in phase B.
- Phase A includes a default removal test confined to a new directory
  under `.temp/`. The opt-in `node test/run.mjs fsremove` passes with Mojo
  1.3.0, including the link to a directory outside the removed tree.
  The runner requires explicit selection.
- The JavaScript stand-ins for `fs` and `crypto` use wrapper objects for
  bytes. The target uses `Uint8Array`. This breaks `fs/bytes`,
  `crypto/sha256-bytes` and `crypto/random` in the stand-in harness.
  The installed native clients and direct comparisons cover file bytes
  in phase A and the full crypto group in phase B.
- Phase B includes timers, Wake and networking. No network module exists.
- A build of an installed client with the Mojo backend, the scope comparison
  and the shared cases are outstanding. Neither the JavaScript stand-ins nor
  direct native calls verify the native declaration links.
