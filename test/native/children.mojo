from std.ffi import external_call
from tsonic_runtime.loop import Loop
from tsonic_native.node_mojo.child_process import system
from check import check, section


def count_descriptors() -> Int:
    var count = 0
    for i in range(128):
        if external_call["fcntl", Int32, num_fixed_args=2](Int32(i), Int32(1)) >= 0:
            count += 1
    return count


def launch(file: String, var arguments: List[String]) raises -> system.NativeChild:
    var plan = system.prepare(file, Span(arguments), None)
    return system.startChild(plan, "/usr/bin:/bin", 1048576, 15)


def unread() raises:
    var child = launch("echo", ["unused"])
    var pipe = system.childPipe(child, 1)
    if not pipe:
        raise Error(system.problem(child).value())
    var output = pipe.take()
    system.waitStatus(child)
    system.endUnread(output)
    check("pipe closed at exit", output.state[].eof and not output.state[].descriptor)
    check("status", system.status(child).value() == 0)
    system.waitStatus(child)
    check("same status", system.status(child).value() == 0)
    check("exited", not system.sendSignal(child, 9))


def interrupted() raises:
    var child = launch("dd", ["if=/dev/zero", "bs=4096", "count=256"])
    var loop = Loop()
    try:
        system.expired(loop, child)
    finally:
        try:
            loop^.end()
        except error:
            raise Error(error.text)
    system.waitStatus(child)
    check("killed", system.killed(child))
    check("signal", system.status(child).value() == -15)


def failed() raises:
    var child = launch("./missing", [])
    check("missing", not system.processId(child))
    check("failure", system.problem(child).value() == "ENOENT")


def main() raises:
    section("own")
    var count = count_descriptors()
    for _ in range(3):
        unread()
        interrupted()
        failed()
        check("descriptor count", count == count_descriptors())
