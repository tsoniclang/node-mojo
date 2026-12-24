// Fails if a copied file differs from the commit of the source that form.json names.
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { form, root, taken } from "../scripts/take-form.mjs";

const different = form.files.filter(path => !taken(path).equals(readFileSync(join(root, path))));
for (const path of different) console.log(`FAIL ${path} differs from ${form.commit}`);
console.log(`${form.files.length - different.length} of ${form.files.length} copied files are equal`);
process.exitCode = different.length === 0 ? 0 : 1;
