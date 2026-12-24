import { arch, availableParallelism, hostname, userInfo } from "node:os";

export function machine() { return arch(); }
export function processors() { return availableParallelism(); }
export function accountFolder() { return userInfo().homedir; }
export function machineName() { return hostname(); }
