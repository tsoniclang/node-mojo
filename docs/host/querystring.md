# node:querystring

The [common querystring contract](https://github.com/tsoniclang/node-js/blob/main/docs/host/querystring.md)
fixes signatures, ordering, errors and limits. The installed clients
are in `contract/cases/querystring` of node-js.

## Parser and serializer

Pin `src/querystring.ts` and `src/querystring/options.ts` together with
`src/url/parts.ts`. The legacy parser owns its separators, maximum
entry count and treatment of plus. Imported QueryEntry values are
snapshots. Neither the parser nor the serializer needs a native call.

Keep order and duplicates, including repeated keys and empty values.
Split once at the selected assignment token, then decode each component.
Use the reference defaults when an option is absent. Preserve the
documented behavior for malformed percent sequences. Encode the UTF-8
bytes of a key and value before joining them, without applying URL
search parameter sorting. Escape and unescape operate on one component.

## Proof

Use the shared clients for empty text, adjacent and custom separators,
escaped punctuation, literal plus, invalid escapes, duplicate names,
Unicode, and finite and unlimited entry counts.

### Files of querystring

- `src/querystring/options.ts`
- `src/querystring.ts`
