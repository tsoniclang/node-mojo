# node:path

The public forms are those of node-js `docs/host/path.md`. POSIX paths on
Linux and macOS use slash rules. Windows paths use both separators on every
host. The functions are lexical. Resolution can ask `system/context.ts` for the
working directory and the current directory of a specific drive. `./path/parts` owns the
single copied `ParsedPath`. `path/posix.ts` forwards the POSIX operations
and type. `join` and `resolve` each take one `...parts: Slice<string>`.
They read the supplied arguments in place and accept zero or more.

| Export | Way |
| --- | --- |
| `sep`, `delimiter` | Slash and colon on POSIX, backslash and semicolon on Windows |
| `parse` | Keep root and original directory separators, trim trailing separators from a component and split its base at the extension. A root alone has an empty base. |
| `format` | Prefer dir over root and base over name plus ext. Insert the dot when missing. Avoid inserting a separator after the root. |
| `toNamespacedPath` | Return POSIX input unchanged. Convert absolute Windows drives and UNC shares to their Windows namespace, preserving device paths. |
| `matchesGlob` | `path/glob.ts` matches by the chosen path syntax. Respect component separators, leading dots, wildcards, bracket classes, alternatives and recursive components. Test against the corresponding Node path module. |

The following rows describe POSIX paths.

| Export | Way |
| --- | --- |
| `isAbsolute` | Begins with `/`. |
| `normalize` | split at `/`; drop empty parts and `.`; `..` removes the part before it, and stays at the front of a relative path. A trailing `/` stays. An empty relative result is `.`. |
| `join(...parts)` | join nonempty parts with `/` and normalize. A later absolute part stays a segment. Zero parts gives `.` |
| `resolve(...parts)` | from the right until an input begins with `/`, else `cwd()` in front; then normalized, without a trailing `/` |
| `relative` | both resolved; the common parts in front are dropped; `..` for each part left in `from`, then the parts left in `to` |
| `dirname` | Ignore trailing slashes and remove the last component and its separator. A name alone gives `.`. Preserve `/` at the root and `//` for `//name`. |
| `basename` | the last part, without trailing `/`; with a suffix, without the suffix unless the part is the suffix. The whole path as suffix gives an empty text. |
| `extname` | from the last `.` of the last part, unless it is the first character or the part is `..` |

`reduced` in `path/lexical.ts` compacts complete components in one
UTF-8 byte buffer. Only ASCII slash and dot have special meaning.
The write cursor never passes the read cursor. Skip empty components
and `.`. For `..`, remove the last ordinary component if present.
Protect the root and any leading parents retained on a relative path.
Keep a trailing separator when the caller requests it. Windows paths
use the same reduction after separating the root and converting
separators to slashes. Check repeated slashes, parents above the root,
Unicode names and trailing separators.

For `basename`, walk the path with `Position`. Retain the original bounds of the last
component while comparing a suffix. If the suffix equals the full path
the result is empty. An empty suffix or one longer than the full path in
UTF-8 bytes uses ordinary basename. For a longer suffix ending in the
entire component, Node keeps the component and any trailing separators.
This includes a path of separators, after the drive prefix on Windows.
For example, `basename("b/", "ab")` gives `"b/"`. The differential cases in
node-js `test/support/paths.mjs` check both path syntaxes. For suffixes containing a supplementary
character the platform checks compare the UTF-8 byte lengths first.
A suffix longer than the path gives the basename without a suffix.
The remaining generated cases use Node directly. Check every path on
each target, including separators alone and a Windows drive.

Glob ranges use signed int64 endpoints. Accumulate magnitudes as
unsigned integers and check each digit before appending it. Compare
an unsigned distance to the step so a range spanning zero is exact
at both extremes. Leading-zero widths count ASCII bytes.

`path/glob.ts` tracks component boundaries in the path and pattern
together in `Starts`. An extended group holds its alternatives and
remaining pattern once across repeated trials. The scanner delegates
stars and braces without consuming a literal that fails to open a
valid expression.

## Windows rules

`src/path/win32.ts` has the same exports for the rules of Windows, which every host needs for `node:path/win32`. It follows `path.win32` of Node: both separators are accepted and `\` is written; a root is a drive (`C:`), a UNC share (`\\server\share`) or a device (`\\.\`, `\\?\`); names that Windows reserves, such as `CON:`, are kept from becoming a device path; `relative` compares without regard to case.

| File | Owns |
| --- | --- |
| `path/lexical.ts` | what both rules share: the parts with `.` and `..` applied, the extension of a name, a name without its suffix (internal) |
| `path/win32root.ts` | the root at the front of a Windows path (internal) |
| `path/win32.ts` | the functions |


These functions declare no native operations. Resolution shares the
working directory query with [process](process.md). On Windows paths,
`driveFolder` first checks the variable named `=` plus the drive, such as
`=C:`. Parsing and matching never read a directory.

### Files of path

- `src/path/glob.ts`
- `src/path/lexical.ts`
- `src/path/parts.ts`
- `src/path/posix.ts`
- `src/path/win32.ts`
- `src/path/win32root.ts`
- `src/path.ts`
