# High-level design of node-mojo

`node-mojo` is the library `node:` for Mojo 1.3.0 on Linux x86-64. A program that uses `node:fs`, `node:path` and the other modules installs it for this platform and keeps its source.

## 1. The form

The modules, exports, types, rules, errors and limits are those of [node-js](https://github.com/tsoniclang/node-js): `docs/design.md` sections 1, 3 and 4, and `docs/scope.md`. They are not repeated here. This library fulfils version 0.1.0 of node-js. A difference from node-js is a defect, except where section 7 or a part below names it.

The bodies are written for Linux. What the form does not fix, such as the text of an error behind its code, is what Linux and Mojo give.

## 2. Files of node-js

A file of node-js that is purely in the language, or only the form and `declare function`, belongs to node-js. This library has an exact copy of it, and nobody edits the copy here. globals-mojo uses the same scripts.

| File | Contents |
| --- | --- |
| `form.json` | the source repository, its commit, and the paths of the copied files |
| `scripts/take-form.mjs` | writes the listed files from that commit. The source is `FORM_SOURCE`, else the folder of its name beside this repository. |
| `test/form.mjs` | compares every byte of every listed file with the commit |

At commit `508ef976f` of node-js every file of its `src` imports a module of Node or JavaScript, so the list is empty. These parts of this library are written by the form of node-js and are to be replaced by copies when node-js has them in files without such an import:

| Here | What |
| --- | --- |
| `src/fs.ts` | the classes `MakeDirectoryOptions`, `RmOptions`, `Stats` |
| `src/fs/stats.ts` | the conversion to `Stats` |
| `src/process.ts` | the class `WriteStream` |

## 3. Layers

| Layer | Files | Contains |
| --- | --- | --- |
| modules | `src/**/*.ts` | the exports, the classes of the form, checks of inputs, everything that the language can express |
| native | `src/**/*.mojo`, with `src/**/*.rules.json` | one function for each call of the system, and the loops that need `errno` |
| system | the C library, `libcrypto.so.3`, the `std` of Mojo | |

A native function is written only for what the language cannot say. Native files use `std` where it does the thing correctly, otherwise the C library through `std.ffi.external_call`. `std.os` is not used for files: its errors do not carry the code of the system, which the form requires.

## 4. Directories

    node-mojo/
        tsonic.json                 { "name": "node:", "targets": ["mojo"], "internal": ["fs/stats", "path/parts", "path/win32", "path/win32root"] }
        package.json                @tsonic/node-mojo
        form.json                   section 2
        scripts/take-form.mjs
        docs/
            HLD.md                  this file
            lld/
                path.md, os.md, process.md, fs.md, crypto.md, tasks.md
        src/
            path.ts                 node:path, the rules for paths with "/", no native file, nothing of Mojo
            path/parts.ts, path/win32.ts, path/win32root.ts
                                    the rules of Windows and what both share, see lld/path.md (internal)
            os.ts                   node:os
            os.mojo, os.rules.json
            process.ts              node:process
            process.mojo, process.rules.json
            fs.ts                   node:fs
            fs.mojo, fs.rules.json  files and folders by name
            fs/stats.ts             what stat gives, to the class Stats (internal)
            fs/promises.ts, .mojo   node:fs/promises, see lld/tasks.md: not written
            timers/promises.ts      node:timers/promises, see lld/tasks.md: not written
            crypto.ts               node:crypto
            crypto.mojo, crypto.rules.json
            syserror.mojo           errno to the error of the language; texts of the C library
            fsfile.mojo             reading, writing and copying a whole file
            fstree.mojo             folders: list, create with parents, remove with contents
        test/
            form.mjs                section 2
            run.mjs                 builds and runs the test programs and compares their output
            native/<module>.mojo    calls the native files as the modules do
            native/fsremove.mojo    rm, which deletes folder trees; runs only when it is named
            native/check.mojo       what the test programs share
            language.mjs            builds the Tsonic files with tsonic-js and runs the cases of node-js
            language/<module>.mjs   stands in for a native file on Node
            paths.mjs               node:path against the posix path of Node for many inputs

**Native files.** A native file stands beside its `.ts`. The build has one package of Mojo for the library, `tsonic_native/<package>`, with a link to every `.mojo` file of `src` under a flat name, so `fs/promises.mojo` is `fs_promises` (tsonic-mojo, part 6). `syserror.mojo`, `fsfile.mojo` and `fstree.mojo` have no external declarations; other native files import them with a relative import, `from .syserror import failure`. The tests make the same links.

## 5. Handles, errors, waiting

- **Handles.** No export of the first version gives a handle to the program. Every file descriptor, `DIR` pointer and block of the C library is closed by the native function that opened it, once, on every way out, also when it raises.
- **Errors.** A native function raises `Error("CODE: text, call 'path'")`. `CODE` is the name that `strerrorname_np` gives for `errno`, the text is that of `strerror`. The backend turns the `Error` into the error of the language with this text.
- **Texts.** A path or a name with a character U+0000 is refused with `ERR_INVALID_ARG_VALUE` before a call, because the C library would see a shorter text. Bytes from the system that are no UTF-8 become U+FFFD.
- **Waiting.** A function without a `Task` blocks its thread as long as the system does. A function with a `Task` never blocks the thread of its caller. Nothing sleeps and asks.
- **State.** No native file has state, because Mojo has no global variables. State for each thread comes only through the loop of the backend; a function that needs it is written after the backend has a form for it.
- **Threads.** The rules say `thread: any`, except `exit`.

## 6. What is shared with other libraries

`src/path.ts` and `src/path/` use nothing of Mojo, so node-js or another library can take them.

## 7. Differences from node-js

| Function | Difference |
| --- | --- |
| `basename(path, suffix)` | a suffix that is longer than the name and ends with it leaves the name as it is. Node also keeps trailing separators in this case. |
| `process` output | a closed pipe ends the program by the signal `SIGPIPE`, as every program of Linux does. |
| errors | the text behind the code is that of the C library. |

## 8. Tests

The cases are those of `node-js/contract/cases`. They run unchanged when the backend builds programs with libraries. Until then:
- the Tsonic files are built with `tsonic-js`, each native file replaced by a stand-in for Node, and run the cases (`test/language.mjs`). This proves the code written in the language and that it passes the checker;
- each native file is called by a Mojo program that prints what the cases print, with further checks that print only when they fail (`test/run.mjs`). What a program creates stays in `.temp/`.

Not proved until then: that the declarations in `src` fit the native files, and the modules that combine both.
