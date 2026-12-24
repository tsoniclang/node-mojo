# node:path

`src/path.ts`. No native file. It imports `cwd` from `./process` and nothing else.

Only the rules for `/` exist, because this library is for Linux. All functions are lexical and read no file.

| Export | Way |
| --- | --- |
| `sep` | `"/"` |
| `isAbsolute` | begins with `/` |
| `normalize` | split at `/`; drop empty parts and `.`; `..` removes the part before it, and stays at the front of a relative path. A trailing `/` stays. An empty relative result is `.`. |
| `join` (1 to 8) | the inputs that are not empty, with `/` between them, then `normalize`; nothing left gives `.` |
| `resolve` (1 to 8) | from the right until an input begins with `/`, else `cwd()` in front; then normalized, without a trailing `/` |
| `relative` | both resolved; the common parts in front are dropped; `..` for each part left in `from`, then the parts left in `to` |
| `dirname` | without trailing `/`, up to the last `/` before the name; a name alone gives `.` |
| `basename` | the last part, without trailing `/`; with a suffix, without the suffix unless the part is the suffix. The whole path as suffix gives an empty text. |
| `extname` | from the last `.` of the last part, unless it is the first character or the part is `..` |

A text is walked with `Position`, because the language has no index into a text. The private functions take the inputs of `join` and `resolve` as a list, so each of the eight signatures is one line.

## Windows rules

`src/path/win32.ts` has the same exports for the rules of Windows, which every host needs for `node:path/win32`. The form of that module is not in node-js yet, so it is listed in `internal` of `tsonic.json` and no program can import it. It follows `path.win32` of Node: both separators are accepted and `\` is written; a root is a drive (`C:`), a UNC share (`\\server\share`) or a device (`\\.\`, `\\?\`); names that Windows reserves, such as `CON:`, are kept from becoming a device path; `relative` compares without regard to case.

| File | Owns |
| --- | --- |
| `path/parts.ts` | what both rules share: the parts with `.` and `..` applied, the extension of a name, a name without its suffix (internal) |
| `path/win32root.ts` | the root at the front of a Windows path (internal) |
| `path/win32.ts` | the functions |
