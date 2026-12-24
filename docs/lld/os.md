# node:os

| Export | Where | Way |
| --- | --- | --- |
| `EOL` | `os.ts` | `"\n"` |
| `platform` | `os.ts` | `"linux"` |
| `tmpdir` | `os.ts` | the first of `TMPDIR`, `TMP`, `TEMP` that is not empty, else `/tmp`; a trailing `/` is removed unless it is the whole text |
| `homedir` | `os.ts`, `os.mojo` | `HOME` if it is set, else the entry of the user in the password database (`std.pwd.getpwuid`) |
| `arch` | `os.mojo` | the target of the build: `x64` or `arm64` |
| `availableParallelism` | `os.mojo` | the number of processors in `sched_getaffinity`, else `sysconf(_SC_NPROCESSORS_ONLN)` |
| `hostname` | `os.mojo` | `gethostname` |

Variables are read with `env` of `node:process`.
