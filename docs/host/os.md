# node:os

| Export | Where | Way |
| --- | --- | --- |
| `EOL` | `os.ts` | `"\n"` |
| `platform` | `os.ts` | `"linux"` or `"darwin"` |
| `tmpdir` | `os.ts` | the first of `TMPDIR`, `TMP`, `TEMP` that is not empty, else `/tmp`; a trailing `/` is removed unless it is the whole text |
| `homedir` | `os.ts`, `os.mojo` | `HOME` if it is set, else the entry of the user in the password database (`std.pwd.getpwuid`) |
| `arch` | `os.mojo` | `x64` or `arm64` |
| `availableParallelism` | `os.mojo` | Use `hw.activecpu` on Darwin. On Linux count the processors in `sched_getaffinity` or use `sysconf(_SC_NPROCESSORS_ONLN)`. Fall back to one. |
| `hostname` | `os.mojo` | `gethostname` |

`os.ts` checks inputs and converts snapshots from `os.mojo`. The portable
value classes are copied from `os/values.ts`. Read the fixed variable names with `variable` of
`system/context.ts`.

| Operations | Linux source |
| --- | --- |
| `devNull`, `endianness` | `/dev/null` and LE on the supported platform |
| `machine`, `release`, `version`, `type` | uname fields |
| `freemem`, `totalmem`, `uptime`, `loadavg` | `MemAvailable` of /proc/meminfo in KiB times 1024. If that file or field is absent use `sysinfo`. Total memory and load averages each take one `sysinfo` call. Scale the memory fields by `mem_unit` and each load by 1/65536. Uptime uses `clock_gettime(CLOCK_BOOTTIME)` including fractional seconds. Keep memory totals in int64 without converting to a floating point number. |
| `getPriority`, `setPriority` | use the current process for an omitted pid. Check −20 through 19 before setting. Distinguish a successful value of −1 from an errno. |
| `cpus` | read CPU model, frequency and per-processor ticks. Read the whole MHz digits as uint32, and convert ticks to milliseconds using the platform tick rate. An unknown speed is zero. Read irq alone, excluding softirq. |
| `userInfo` | read the password record for the current id and copy out the public fields |
| `networkInterfaces` | getifaddrs, sorted by name using `src/text/order.ts`, with addresses in platform order. Require both IFF_UP and IFF_RUNNING on link and IP entries. Format six MAC bytes, filling missing bytes with zero. Copy the address fields before freeing the list. |
| `constants` | Build fresh maps in `os/constants.ts` from the signal rows of system/signals.mojo, error rows of system/errno.mojo and common priorities. |

`networkSnapshot` reads link addresses and IP entries in two passes
over one platform list. Publish the names and one owned `NetworkRow`
per IP entry. Each row includes its index in the names and its address
fields. Its getters read only the owned data, so they cannot fail or
retain loans and can run on any thread. Preserve every entry for each
interface when sorting the names.

Process signal lookup uses the signal table directly, without constructing the two other maps.

The shared installed OS case compares all constant names and values with
Node in both directions. Compare exact interface names, counts and address fields in Node order within each name. Compare fluctuating measurements with tolerance.
Read the memory and CPU records into local buffers. A missing MemAvailable
field or missing meminfo file permits the fallback. Propagate other errors.

## Rules

The host implementations live in `src/system/os_linux.mojo` and
`src/system/os_darwin.mojo`. The private `system/host` module reads
the platform flag and copies the shared error and signal rows into
fresh lists for each call. `os.rules.json` covers the native queries. The architecture query returns
the architecture fixed at compilation. It and `processors` always return a value.
The boot time query uses a valid clock id and local timespec, so it is total on Linux. Their inputs
and the scratch affinity mask are local. System, CPU, host, network and
priority queries can also run on any thread because they use local
records, release acquired storage before returning and read thread-local
errno. Propagate system and range failures. Account and environment access
use the program thread because the library may return shared storage.
No function keeps a loan or invokes a program callback.

### Files of os

- `src/os/constants.ts`
- `src/os/values.ts`
- `src/os.mojo`
- `src/os.rules.json`
- `src/os.ts`

## Darwin arm64

Use the Darwin utsname field width, the one-byte address family after
sockaddr length, AF_LINK for hardware addresses and the variable name
length of sockaddr_dl. Use sysctl for physical memory and processor
identity, Mach host statistics for free pages and per-processor
ticks, and getloadavg for the three averages. Convert tick counts to
milliseconds and free the returned Mach array. Report zero for an
unknown clock frequency and separately unavailable interrupt ticks.
Return the signal and errno numbers of Darwin. The process module
uses the same platform and signal tables. Read only the free page count
of HOST_VM_INFO for `freemem()`. Multiply by the system page size.
