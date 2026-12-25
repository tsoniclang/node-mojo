# The cases of node:process and node:os, through the native functions that process.ts and os.ts call.
from check import check, section
from tsonic_native.node_mojo.os import accountFolder, targetArchitecture, machineName, processors
from tsonic_native.node_mojo.process import (
    onFirstThread, processNumber, programArguments, variable, workingFolder, writeDescriptor,
)


def shown(value: Optional[String]) -> String:
    return value.value() if value else String("null")


def main() raises:
    section("process/env")
    writeDescriptor(1, "[" + shown(variable("toString")) + "]\n")
    writeDescriptor(1, "[" + shown(variable("TSONIC_CASE_NOT_SET")) + "]\n")

    section("own")
    var arguments = programArguments()
    check("argv", len(arguments) == 4 and arguments[0] == arguments[1] and arguments[2] == "one two")
    check("argv-unicode", arguments[3] == "é")
    check("cwd", workingFolder().startswith("/"))
    check("env-set", shown(variable("NODE_MOJO_SET")) == "x=y é")
    check("env-empty", shown(variable("NODE_MOJO_EMPTY")) == "")
    check("first-thread", onFirstThread())
    check("pid", processNumber() > 0)
    check("arch", targetArchitecture() == "x64" or targetArchitecture() == "arm64")
    check("processors", processors() > 0)
    check("account", accountFolder().startswith("/"))
    check("hostname", machineName().byte_length() > 0)
    var long = String("0123456789") * 20000
    writeDescriptor(2, long)
