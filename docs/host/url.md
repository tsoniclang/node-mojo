# node:url

The [reference contract](https://github.com/tsoniclang/node-js/blob/main/docs/host/url.md)
defines the exported classes, overloads and legacy behavior. `src/url.ts`
owns the public wrappers. Use the [shared source set](../HLD.md#2-shared-files)
for parsing, setters, serialization, parameter entries, ordering, text
encoding and domain conversion. `src/url/parts.ts` comes from node-js.

## Identity and mutation

The `node:url` classes `URL` and `URLSearchParams` are `Copyable` handles
to shared mutable data, while the `js:` classes with the same names own
their data uniquely. Use `copy` to make an alias. Check mutations through
a copied handle and the live view after replacing a query.

`url/params.ts` owns the private handles. Copies of a URL or parameter
handle share the same mutable contents. A URL makes a single parameter list on the first call to
`searchParams`. Earlier reads use the original encoded query. Until
the list exists, setting search or href stores only that query. The
first caller attaches the parsed pairs to shared URL storage before
returning a view. Every alias observes the same list for the rest of
the URL's lifetime. Mutating that list updates the query, and replacing
the URL's search or href updates the same list. Snapshot queries return
owned values in iteration order. Stable sorting compares UTF-8 bytes. A null initializer makes an empty list.
The second arguments to `has` and `delete` select by both name and value.

`url/params.mojo` supplies the storage of `URLHandle` and
`URLSearchParamsHandle` using reference-counted `ArcPointer` values.
`url/params.rules.json` states the effects. Store the path as one text
and a flag for a path without segments. During parsing, keep the encoded segments in one byte list.
Each segment starts with a slash, including empty segments. A percent-encoded
slash is data. Shortening removes the last separator and the bytes after it
unless the only segment is a file drive. Decode the list once for storage.
The query handle owns the entries and the change flag. An update reads
the relevant fields, computes the replacement in Tsonic and commits
the change in one native call. For a full replacement, pass the
authority and location as two owned parts. The authority carries
scheme, credentials, host and port. The location carries the path,
opaque flag, query, fragment and entries for any already attached list. Both are plain
storage whose construction keeps no loans and cannot fail.
Storage implements no URL or encoding
rules. The setters for href and search reset the contents of the
existing parameter handle in place. The private list is a sequence
of adjacent name and value strings. The constructor and replacement
methods take complete pairs. Read an index only below the current pair
count. No native reference or mutable loan escapes the storage call.
The shared `serializePath` takes the stored path text directly and guards
an initial double slash on a hostless hierarchical URL.

Parse an input with an optional base before making or replacing a URL.
An invalid input, base or new href raises `ERR_INVALID_URL`. The
static forms `canParse` and `parse` return false and null respectively
for invalid URLs. An ICU load error still propagates. Other setters
retain ignored fields. Preserve the text encoding of an untouched query.

## Conversions

Resolve a relative Linux path against the working directory, percent
encode it and keep a final slash. A file URL requires a file scheme
and an empty hostname after normalization. Reject `%2F` and `%2f` before decoding.
HTTP options are a snapshot including the query and decoded credentials.
These conversions open no file and start no network operation.
`url/legacy.ts` owns legacy parsing, formatting and resolution.
Escape the search text and build a query only when requested.
Group repeated names in first-seen order with values in input order. In the
legacy form, preserve a written standard port and dot segments in
`parse`. In `resolve`, a new scheme or authority can replace the
base. For a hierarchical base, a relative path replaces its last segment and removes dot
segments. With no path, inherit the base path and use the new query if
present. An empty search permits formatting the query entries.

## Native rules

Storage methods use the program thread because aliasing handles allow
changes to the same fields. Accesses take valid handles and replace or
return owned values directly, without fallible system calls. No storage
method can fail, invoke a callback or keep a borrowed input.

The common host conversion code comes from globals-mojo.
The [domain rules](https://github.com/tsoniclang/globals-mojo/blob/main/docs/web/url.md#domains) cover both directions. Use the `icu` conda package or system library. The `common()`
operation selects an ICU release from 99 down to 74 on first use. The
service belongs to the calling thread. Domain conversion may run on any
thread because it requests that thread's own handle and allocates results
for each call. Only the Intl operations on the web provider need the
additional formatting library. ASCII input to `domainToASCII` is lowercased
without ICU. A rejected domain gives empty text. If decoding an `xn--`
label fails validation, keep the ASCII domain. No native call retains a loan
or calls the program. Check both domain directions, invalid updates,
live aliases, sorted entries, file paths and legacy resolution.

### Files of url

- `src/url/__init__.mojo`
- `src/url/authority.ts`
- `src/url/endpoint.ts`
- `src/url/host.mojo`
- `src/url/host.rules.json`
- `src/url/host.ts`
- `src/url/ipv4.ts`
- `src/url/ipv6.ts`
- `src/url/legacy.ts`
- `src/url/list.ts`
- `src/url/params.mojo`
- `src/url/params.rules.json`
- `src/url/params.ts`
- `src/url/parser.ts`
- `src/url/parts.ts`
- `src/url/path.ts`
- `src/url/percent.ts`
- `src/url/query.ts`
- `src/url/record.ts`
- `src/url/setters.ts`
- `src/url.ts`
