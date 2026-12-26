# node:querystring

The [common querystring contract](https://github.com/tsoniclang/node-js/blob/main/docs/host/querystring.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/querystring` of node-js.

## Parser and serializer

Pin `src/querystring.ts` and `src/querystring/options.ts` together with
`src/url/parts.ts`. The legacy parser owns its separators, maximum
entry count and treatment of plus. Imported QueryEntry values are
snapshots. Neither the parser nor the serializer needs a native call.

Keep each entry in input order. Serialization groups repeated values by key in order of first appearance.
Split on `&` and then at the first `=`. Empty segments count toward `maxKeys` but produce no entries.
The default limit is 1,000. Zero allows all entries. Decode each component, mapping plus to space only in `parse`. Preserve the
documented behavior for malformed percent sequences. Encode the UTF-8
bytes of a key and value before joining them, without applying URL
search parameter sorting. Escape and unescape operate on one component.

## Proof

Use the shared clients for empty values, adjacent separators,
escaped punctuation, literal plus, invalid escapes, duplicate names,
Unicode and a finite entry count. Include empty input and `maxKeys = 0`
with more than 1,000 entries to check the unlimited form.

### Files of querystring

- `src/querystring/options.ts`
- `src/querystring.ts`
