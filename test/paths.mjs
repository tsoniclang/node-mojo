// A case that compares node:path of this library with the posix path of Node for many inputs. It is used by
// language.mjs.
import { posix, win32 } from "node:path";

// The working folder of the program while it runs, because resolve and relative read it.
export const folder = "/usr/lib";

const paths = ["", ".", "..", "/", "//", "///", "a", "a/", "a//", "/a", "//a", "/a/", "a/b", "a//b", "a/b/", "/a/b/c",
    "./a", "../a", "a/.", "a/..", "a/../..", "a/../../b", "/..", "/../a", "a/./b/../c", ".hidden", "a/.hidden", "a.txt",
    "a.b.c", "a.", "..a", "...", ".a.b", "a.b/", "a/b.txt/", "é/ü.ß", "/é", ". /a", "a b/c d"];
const pairs = ["", ".", "/", "a", "a/b", "/a/b", "../c", "..", "b/.."];
const suffixes = ["", "a", ".txt", "b.txt", "/", "txt"];
const windows = ["\\", "\\\\", "C:", "C:\\", "C:/a/b", "c:a", "C:..\\x", "d:\\a\\", "\\\\server", "\\\\server\\share",
    "\\\\server\\share\\", "//server/share/a/b", "\\\\.\\PHYSICALDRIVE0", "\\\\?\\C:\\a", "\\\\?\\COM1:", "CON:", "con:a", "NUL", "CONx",
    "a\\CON:b", "a:b", "x:\\..", "a\\..\\C:", ".\\C:x", "a\\b\\..\\c", "C:\\a.txt", "C:.hidden", "\\a\\b.c", "a:\\", "1:x",
    "test:", "a\\b:", "..\\..\\a", "C:\\A\\b"];
const windowsPairs = ["", ".", "\\", "C:", "C:\\a", "c:\\A\\b", "D:\\x", "\\\\s\\h\\a", "\\\\s\\i", "\\\\t\\h", "a\\b", "..", "//", "\\a", "CON:"];

export function pathCase(windowsRules = false) {
    const rules = windowsRules ? win32 : posix;
    const calls = [];
    for (const path of windowsRules ? [...paths, ...windows] : paths) {
        for (const name of ["basename", "dirname", "extname", "isAbsolute", "normalize"]) calls.push([name, path]);
        for (const suffix of suffixes) {
            // The one difference that the design names: the suffix is longer than the name and ends with it.
            const found = rules.basename(path);
            if (!(suffix !== found && suffix.endsWith(found))) calls.push(["basename", path, suffix]);
        }
    }
    const twos = windowsRules ? windowsPairs : pairs;
    for (const first of twos) {
        for (const second of twos) for (const name of ["join", "relative", "resolve"]) calls.push([name, first, second]);
    }
    const names = ["basename", "dirname", "extname", "isAbsolute", "join", "normalize", "relative", "resolve"];
    const lines = calls.map(([name, ...inputs]) => `    stdout().write(\`[\${${name}(${inputs.map(value => JSON.stringify(value)).join(", ")})}]\\n\`);`);
    const source = `import { ${names.join(", ")} } from "node:path${windowsRules ? "/win32" : ""}";\nimport { stdout } from "node:process";\n\nexport function main(): void {\n${lines.join("\n")}\n}\n`;
    const before = process.cwd();
    process.chdir(folder);
    const expected = calls.map(([name, ...inputs]) => `[${rules[name](...inputs)}]\n`).join("");
    process.chdir(before);
    return { source, expected };
}
