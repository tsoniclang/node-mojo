// Fails if a copied file differs from the commit of the source that form.json names.
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { files, root, taken } from "../../scripts/take-form.mjs";

const different = [...files.keys()].filter(path => !taken(path).equals(readFileSync(join(root, path))));
for (const path of different) console.log(`FAIL ${path} differs from ${files.get(path).commit}`);
console.log(`${files.size - different.length} of ${files.size} copied files are equal`);
process.exitCode = different.length === 0 ? 0 : 1;
