# node:url

The [reference contract](https://github.com/tsoniclang/node-js/blob/main/docs/host/url.md)
defines the exported classes, overloads and legacy behavior. `src/url.ts`
owns the public wrappers. Use the [shared source set](../HLD.md#2-shared-files)
for parsing, setters, serialization, parameter entries, ordering, text
encoding and domain conversion. `src/url/parts.ts` comes from node-js.

## Identity and mutation

`url/params.ts` owns the private handles. Copies of a URL or parameter
handle share the same mutable contents. A URL keeps one parameter list
for its lifetime. Mutating that list updates the query, and replacing
the URL's search or href updates the same list. Snapshot queries return
owned values in iteration order. A null initializer makes an empty list.
The second arguments to `has` and `delete` select by both name and value.

Parse an input with an optional base before making or replacing a URL.
Construction and an invalid href fail with `ERR_INVALID_URL`. The
nonthrowing forms return false or null on an invalid URL. Other setters
retain ignored fields. Preserve the text encoding of an untouched query.

## Conversions

Resolve a relative Linux path against the working directory, percent
encode it and keep a final slash. A file URL requires a file scheme
and a local host. Reject encoded path separators before decoding.
HTTP options are a snapshot including the query and decoded credentials.
These conversions open no file and start no network operation.
`url/legacy.ts` owns legacy parsing, formatting and resolution. Preserve
the raw search string and build a query only when requested.

## Native rules

The shared `url/host.mojo` and `url/host.rules.json` come from
globals-mojo. Domain conversions use a thread-safe loader and call-local
allocated results, so they may run on any thread. Each releases its
result exactly once. The library load can fail. Invalid input gives the
empty conversion result specified by Node. No native call retains a loan
or calls the program. Check both domain directions, invalid updates,
live aliases, sorted entries, file paths and legacy resolution.
