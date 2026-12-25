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

`os.ts` checks inputs and converts snapshots from `os.mojo`. The portable
value classes are copied from `os/values.ts`. Variables are read with
`env` of `node:process`.

| Operations | Linux source |
| --- | --- |
| `devNull`, `endianness` | `/dev/null` and LE on the supported platform |
| `machine`, `release`, `version`, `type` | uname fields |
| `freemem`, `totalmem`, `uptime`, `loadavg` | system information, three load averages and elapsed boot time. Check memory totals against 9007199254740991 bytes. |
| `getPriority`, `setPriority` | use the current process for an omitted pid. Check −20 through 19 before setting. Distinguish a successful value of −1 from an errno. |
| `cpus` | read CPU model, frequency and per-processor ticks. Convert to MHz and milliseconds with the platform tick rate. An unknown speed is zero. |
| `userInfo` | read the password record for the current id and copy out the public fields |
| `networkInterfaces` | getifaddrs, sorted by name with addresses in platform order. Copy the address fields before freeing the list. |
| `constants` | build fresh signal, errno and priority maps from Linux names and values |

## Rules

`os.rules.json` covers the native queries. The architecture query uses
the compilation target. `processors` falls back from affinity to online
processors and finally one, so both operations are total. Their inputs
and the scratch affinity mask are local. System, CPU, host, network and
priority queries can also run on any thread because they use local
records, release acquired storage before returning and read thread-local
errno. Propagate system and range failures. Account and environment access
use the program thread because the library may return shared storage.
No function keeps a loan or invokes a program callback.
