import { isMainThread } from "node:worker_threads";

export function writeDescriptor(descriptor, text) { (descriptor === 2 ? process.stderr : process.stdout).write(text); }
export function programArguments() { return [process.argv[0], ...process.argv.slice(1)]; }
export function workingFolder() { return process.cwd(); }
export function variable(name) { return Object.hasOwn(process.env, name) ? process.env[name] : null; }
export function onFirstThread() { return isMainThread; }
export function endProgram(code) { process.exit(code); }
export function processNumber() { return process.pid; }
