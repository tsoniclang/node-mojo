# Differences of the targets

Programs using `node:` across targets should rely on the name, type
and purpose of each operation. Numeric behavior belongs to the native
target. The language's own rules for operators, conversions and printed
numbers and the wire formats of protocols still apply.

| Subject | Mojo on Linux x86-64 | JavaScript |
| --- | --- | --- |
| Performance marks | `js:performance` and `node:perf_hooks` keep separate marks and observers. Each clock uses the process start time from `/proc/self/stat` when available and the first use otherwise. | The two libraries use the same host timeline. |
| `eventLoopUtilization()` | The first call starts measurement and returns zeroes. | Node starts measuring when its event loop starts. |
| `node:util` legacy text encodings | Uses the host ICU mapping. ISO-8859-16 and x-user-defined fail at construction with `ERR_ENCODING_NOT_SUPPORTED`. | Node 26 accepts both labels. |
| HTTP/2 stream completion | The protocol state records a half-close separately. | Node can report the same completion for a half-close and a fully closed stream. |
| HTTP/1.0 transfer coding | The parser rejects a Transfer-Encoding field in a request or response under RFC 9112 section 6.1. | Node 26.13.1 accepts a chunked HTTP/1.0 response. |
| TLS protocol range | Only TLS 1.2 and TLS 1.3 can be negotiated. Earlier bounds are accepted in a context. | The negotiated version depends on Node and its OpenSSL configuration. |
| TLS ticket keys | Opaque bytes of the length reported by OpenSSL. | Node supplies 48 opaque bytes. |
| Invalid CA text | Context creation rejects an unreadable CA certificate. | Node 26.13.1 can create a context from malformed CA text without reporting a parse error. |
| TLS trust | OpenSSL uses the system trust locations, including SSL_CERT_FILE and SSL_CERT_DIR. An explicit ca replaces those locations. | Node uses its configured trust roots. An explicit ca replaces them. |
| Descriptor exhaustion | When a Mojo server runs out of file descriptors, macOS closes the waiting connection and Linux keeps it. | Node closes the waiting connection on both systems. |
| Missing paths | Only ENOENT gives null with `throwIfNoEntry=false`. A path below a regular file always gives ENOTDIR. | `statSync` returns null in that case. |
| Copying a symbolic link | Preserving a link copies the name even for a missing target. | `cpSync` checks the target of a link passed directly as the source. |
| Workers | A worker runs an executable in a separate process. Native stack and heap settings apply. Nonempty VM options and explicit VM limits are unsupported. Until the first worker identity check, a worker whose parent is killed externally can continue running. | A worker runs an entry module in a separate V8 isolate. |
| Child output after exit | Close an untouched stdout or stderr on exit. A late read sees EOF and a grandchild writing that pipe can get EPIPE. | Node drains the unread pipe. |
| Recursive file watches | Watch each directory before scanning its children. Report a move into the tree and the names discovered beneath it. Watch changes to child symlinks without following them. | Node can also report a change at a link when its target changes. Both platforms can combine or repeat events, including during traversal of nested folders. Applications must not rely on the event count. |
| File sizes, lengths and positions | Nonnegative int64, also above 2⁵³. The filesystem can refuse a value. | A Node Number must remain an exact integer. |
| Permission modes | Pass uint32 to the Linux mode_t operation. | Node accepts a signed 32-bit range. |
| Process and system queries | Integer counts, microseconds and bytes go directly through their declared integer types. Measurements with fractional units use floats. | Some native records contain Numbers. |
| Timers | Convert all uint32 milliseconds directly to uint64 nanoseconds. Zero is zero. | Node changes delays outside its interval and warns for overflow. |
| Byte lengths and allocations | Subject to the count type, available memory and the actual system or library call. | Node and V8 impose their own maxima. |
| Text | UTF-8 byte offsets and ordering. Use UTF-16 units only for a named encoding or format that requires them. | JavaScript strings have UTF-16 code units. |
| Buffer Latin-1 and ASCII | One low byte per Unicode scalar. The explicit UTF-16LE encoding writes surrogate pairs. | One low byte per UTF-16 code unit. |
| Scheduling and lifetime | After main the loop waits for background tasks. A timer alone cannot hold it open. | Referenced work can keep the event loop running. |
| Output bounds | Compression accepts a nonnegative int64 bound. Crypto uses the actual OpenSSL parameter widths and available memory. | Node applies its own limits to random bytes, key lengths and the compression result. |
| Numeric fields in `util.format` | `%d`, `%i` and `%f` parse trimmed text with `float64.parse`, giving NaN if it fails, and `%i` discards the fraction. | Node uses Number, parseInt and parseFloat respectively. |
| Numeric edge cases | Rounding, overflow and special values follow native operations. | Number operations follow JavaScript. |

Common clients exercise values where the results agree. Keep platform-only
expectations with the corresponding provider. `test/platform/numbers.ts`
checks integer boundaries, supplementary characters, zero delay and
cancellation of a timer set for 4,294,967,295 milliseconds. Also verify
file offsets above 2⁵³.
