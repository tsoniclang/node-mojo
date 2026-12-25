# node:fs

`fs.ts` checks the arguments and exposes the common types. The native file
is `fs.mojo` for a single module or `fs/__init__.mojo` when the package
contains native submodules. It delegates to `fsfile.mojo` and `fstree.mojo`.
Both synchronous and task forms use the same Linux operations.

## Functions

| Export | Way in Mojo |
| --- | --- |
| `statSync`, `lstatSync` | `stat`, `lstat`. The function gives four numbers: mode, size, seconds and nanoseconds of the change of the contents. The Tsonic conversion makes the `Stats` of them: a size above 9007199254740991 is `ERR_OUT_OF_RANGE`; `mtimeMs` is `seconds * 1000 + nanoseconds / 1000000`. |
| `existsSync` | `access(F_OK)`, which follows links; every failure is `false` |
| `readFileSync` | `open`, `fstat` for the size to reserve, `read` until the end. The text form keeps a byte order mark. A folder fails in `read` with `EISDIR`. Encodings other than `utf8` are refused in `fs.ts`. |
| `writeFileSync`, `appendFileSync` | `open` with create and truncate or append, mode 0666 before the process mask. Write every byte, encoding text as UTF-8 without a BOM |
| `copyFileSync` | the target gets the mode of the source. The same file twice does nothing. `copy_file_range`, and `read` with `write` where the file systems do not allow it. |
| `mkdirSync` | `mkdir` with mode 0777 before the mask. With `recursive`: parents first; an existing folder is no error, an existing file is `EEXIST`. No check before the creation. |
| `mkdtempSync` | `mkdtemp` of the supplied path prefix with `XXXXXX`, with exclusive creation |
| `readdirSync` | `opendir`, `readdir`, `closedir`; without `.` and `..`, in the order of the file system |
| `realpathSync` | `realpath` resolves parent links and gives an absolute path |
| `renameSync`, `symlinkSync`, `unlinkSync` | `rename` reports EXDEV across volumes. Use `symlink` and `unlink` directly and report a missing path at unlink. |
| `rmSync` | below |

## rm

1. `lstat`. A missing path is `ENOENT`, or nothing with `force`.
2. A folder without `recursive` is `EISDIR`.
3. A file or a link is removed with `unlink`. A link is never followed.
4. A folder is opened with `O_NOFOLLOW`, and its entries are removed relative to this descriptor (`openat`, `unlinkat`), so a folder that is replaced by a link while this runs is not entered. With `force`, an entry that is already gone is no error.

The walk has one open descriptor for each level of the tree.

## Rules

Every operation above except `existsSync` can raise. A slice of bytes is read during the call only.
