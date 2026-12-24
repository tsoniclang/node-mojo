// A case that compares node:path of this library with the posix path of Node for many inputs. It is used by
// language.mjs.
import { posix } from "node:path";

// The working folder of the program while it runs, because resolve and relative read it.
export const folder = "/usr/lib";

const paths = ["", ".", "..", "/", "//", "///", "a", "a/", "a//", "/a", "//a", "/a/", "a/b", "a//b", "a/b/", "/a/b/c",
    "./a", "../a", "a/.", "a/..", "a/../..", "a/../../b", "/..", "/../a", "a/./b/../c", ".hidden", "a/.hidden", "a.txt",
    "a.b.c", "a.", "..a", "...", ".a.b", "a.b/", "a/b.txt/", "é/ü.ß", "/é", ". /a", "a b/c d"];
const pairs = ["", ".", "/", "a", "a/b", "/a/b", "../c", "..", "b/.."];
const suffixes = ["", "a", ".txt", "b.txt", "/", "txt"];

export function pathCase() {
    const calls = [];
    for (const path of paths) {
        for (const name of ["basename", "dirname", "extname", "isAbsolute", "normalize"]) calls.push([name, path]);
        for (const suffix of suffixes) {
            // The one difference that the design names: the suffix is longer than the name and ends with it.
            const found = posix.basename(path);
            if (!(suffix !== found && suffix.endsWith(found))) calls.push(["basename", path, suffix]);
        }
    }
    for (const first of pairs) {
        for (const second of pairs) for (const name of ["join", "relative", "resolve"]) calls.push([name, first, second]);
    }
    const names = ["basename", "dirname", "extname", "isAbsolute", "join", "normalize", "relative", "resolve"];
    const lines = calls.map(([name, ...inputs]) => `    stdout().write(\`[\${${name}(${inputs.map(value => JSON.stringify(value)).join(", ")})}]\\n\`);`);
    const source = `import { ${names.join(", ")} } from "node:path";\nimport { stdout } from "node:process";\n\nexport function main(): void {\n${lines.join("\n")}\n}\n`;
    const before = process.cwd();
    process.chdir(folder);
    const expected = calls.map(([name, ...inputs]) => `[${posix[name](...inputs)}]\n`).join("");
    process.chdir(before);
    return { source, expected };
}
