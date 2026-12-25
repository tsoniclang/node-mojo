# node:path

The public forms are those of node-js `docs/host/path.md`. The Linux and
POSIX forms use slash rules. Windows paths use both separators on every
host. The functions are lexical. Resolution can ask `./process` for the
working directory. `./path/parts` contains shared operations.

| Export | Way |
| --- | --- |
| `sep` | `"/"` |
| `isAbsolute` | begins with `/` |
| `normalize` | split at `/`; drop empty parts and `.`; `..` removes the part before it, and stays at the front of a relative path. A trailing `/` stays. An empty relative result is `.`. |
| `join(...parts)` | join nonempty parts with `/` and normalize. A later absolute part stays a segment. Zero parts gives `.` |
| `resolve(...parts)` | from the right until an input begins with `/`, else `cwd()` in front; then normalized, without a trailing `/` |
| `relative` | both resolved; the common parts in front are dropped; `..` for each part left in `from`, then the parts left in `to` |
| `dirname` | without trailing `/`, up to the last `/` before the name; a name alone gives `.` |
| `basename` | the last part, without trailing `/`; with a suffix, without the suffix unless the part is the suffix. The whole path as suffix gives an empty text. |
| `extname` | from the last `.` of the last part, unless it is the first character or the part is `..` |

Walk each path with `Position`. Retain the original bounds of the last
component while comparing a suffix. If the suffix equals the full path
the result is empty. An empty suffix or one longer than the full path in
UTF-16 units uses ordinary basename. For a longer suffix ending in the
entire component, Node keeps the component and any trailing separators.
This includes a path of separators, after the drive prefix on Windows.
For example, `basename("b/", "ab")` gives `"b/"`. The differential cases in
`test/paths.mjs` check both path syntaxes, including supplementary characters.

## Windows rules

`src/path/win32.ts` has the same exports for the rules of Windows, which every host needs for `node:path/win32`. It follows `path.win32` of Node: both separators are accepted and `\` is written; a root is a drive (`C:`), a UNC share (`\\server\share`) or a device (`\\.\`, `\\?\`); names that Windows reserves, such as `CON:`, are kept from becoming a device path; `relative` compares without regard to case.

| File | Owns |
| --- | --- |
| `path/parts.ts` | what both rules share: the parts with `.` and `..` applied, the extension of a name, a name without its suffix (internal) |
| `path/win32root.ts` | the root at the front of a Windows path (internal) |
| `path/win32.ts` | the functions |
