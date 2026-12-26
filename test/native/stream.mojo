from std.ffi import external_call
from std.memory import ArcPointer
from tsonic_native.node_mojo.stream.descriptor import Descriptor
from tsonic_native.node_mojo.stream.native import (
    Adoption, NativeStream, adopt, checkWrite, closePort, detach, endWriting, pause,
    takeBytes, waitRead, waitWrite, writeSome
)
from tsonic_native.node_mojo.system.descriptor import O_CLOEXEC, O_NOCTTY, O_NONBLOCK, O_RDONLY, open_path, close_descriptor
from tsonic_native.node_mojo.system.descriptor import set_cloexec, set_nonblocking
from tsonic_runtime.loop import Loop
from tsonic_runtime.task import Pending, Work
from check import check, section


def finish(mut loop: Loop, var pending: Pending[NoneType]):
    try:
        loop.finish(pending^, "stream.mojo")
    except problem:
        print("FAIL", problem.text)


def stream(fd: Int32, owns: Bool = True) raises -> Adoption:
    return adopt(NativeStream.opened(Descriptor.inspect(fd, owns)), owns)


def flags(fd: Int32) -> Int32:
    return external_call["fcntl", Int32, num_fixed_args=2](fd, Int32(3))


def borrowed(mut loop: Loop) raises:
    var pair = Array[Int32, 2](fill=-1)
    check("pipe", external_call["pipe", Int32](pair.unsafe_ptr()) == 0)
    var before = flags(pair[0])
    var input = stream(pair[0], False)
    check("empty pipe", not takeBytes(loop, input))
    pause(loop, input, True)
    var paused = waitRead(loop, input)
    pause(loop, input, False)
    finish(loop, paused^)
    detach(input)
    waitRead(loop, input).close(loop)
    detach(input)
    var read = waitRead(loop, input)
    closePort(loop, input)
    finish(loop, read^)
    check("borrowed flags intact", flags(pair[0]) == before and before >= 0)
    try:
        _ = takeBytes(loop, input)
        check("closed reader", False)
    except error:
        check("closed reader", String(error).startswith("ERR_STREAM_PREMATURE_CLOSE"))
    close_descriptor(pair[1])
    var next = stream(pair[0], False)
    check("borrowed EOF", not takeBytes(loop, next))
    check("borrowed fd still open", flags(pair[0]) == before)
    closePort(loop, next)
    close_descriptor(pair[0])


def interrupt(mut loop: Loop) raises:
    var pair = Array[Int32, 2](fill=-1)
    check("socketpair", external_call["socketpair", Int32](
        Int32(1), Int32(1), Int32(0), pair.unsafe_ptr()
    ) == 0)
    for index in range(2):
        set_cloexec(pair[index])
        set_nonblocking(pair[index])
    var both = stream(pair[0])
    var bytes = Array[UInt8, 8192](fill=17)
    while writeSome(both, Span(bytes), 0) > 0:
        pass
    var read = waitRead(loop, both)
    var write: Pending[NoneType]
    try:
        write = waitWrite(loop, both)
    except error:
        read^.close(loop)
        raise error^
    closePort(loop, both)
    closePort(loop, both)
    finish(loop, read^)
    finish(loop, write^)
    check("closed socket", flags(pair[0]) == -1)
    try:
        checkWrite(both)
        check("closed writer", False)
    except error:
        check("closed writer", String(error).startswith("ERR_STREAM_PREMATURE_CLOSE"))
    close_descriptor(pair[1])


@fieldwise_init
struct Drain(Work):
    comptime Result = Int
    var fd: Int32

    def run(deinit self) raises -> Int:
        var total = 0
        var block = Array[UInt8, 4096](fill=0)
        while True:
            _ = external_call["usleep", Int32](UInt32(100))
            var count = external_call["read", Int](self.fd, block.unsafe_ptr(), len(block))
            if count <= 0:
                close_descriptor(self.fd)
                return total if count == 0 else -1
            for i in range(count):
                if block[i] != UInt8((total + i) % 251):
                    close_descriptor(self.fd)
                    return -1
            total += count


def transfer(mut loop: Loop) raises:
    var pair = Array[Int32, 2](fill=-1)
    check("pipe", external_call["pipe", Int32](pair.unsafe_ptr()) == 0)
    check("nonblocking output", external_call["fcntl", Int32, num_fixed_args=2](
        pair[1], Int32(4), flags(pair[1]) | O_NONBLOCK
    ) == 0)
    var sink = stream(pair[1])
    var bytes = List[UInt8](capacity=1048576)
    for i in range(1048576):
        bytes.append(UInt8(i % 251))
    var blocked = False
    var pending = loop.work(Drain(pair[0]))
    try:
        var offset = UInt32(0)
        while offset < UInt32(len(bytes)):
            var count = writeSome(sink, Span(bytes), offset)
            if count == 0:
                blocked = True
                finish(loop, waitWrite(loop, sink))
            offset += count
        endWriting(loop, sink)
    except error:
        pending^.close(loop)
        raise error^
    try:
        check("slow reader", loop.finish(pending^, "stream.mojo") == len(bytes))
    except problem:
        print("FAIL", problem.text)
    check("backpressure", blocked)


@fieldwise_init
struct Hold(Work):
    comptime Result = Int32
    var lease: ArcPointer[Descriptor]
    var ack: Int32
    var stop: Int32

    def run(deinit self) raises -> Int32:
        return self._run()

    def _run(self) raises -> Int32:
        var byte: UInt8 = 1
        _ = external_call["write", Int](self.ack, Pointer(to=byte), Int(1))
        _ = external_call["read", Int](self.stop, Pointer(to=byte), Int(1))
        return flags(self.lease[].fd)


def holding(mut loop: Loop) raises:
    var pair = Array[Int32, 2](fill=-1)
    var signal = Array[Int32, 2](fill=-1)
    check("ack pipe", external_call["pipe", Int32](pair.unsafe_ptr()) == 0)
    check("release pipe", external_call["pipe", Int32](signal.unsafe_ptr()) == 0)
    var fd = open_path("/bin/sh", O_RDONLY)
    var port = stream(fd)
    var before = flags(fd)
    var job = loop.work(Hold(port.port[].stream.state[].descriptor.value(), pair[1], signal[0]))
    var byte: UInt8 = 0
    _ = external_call["read", Int](pair[0], Pointer(to=byte), Int(1))
    closePort(loop, port)
    var another = external_call["open", Int32, num_fixed_args=2]("/dev/null\0".as_bytes().unsafe_ptr(), O_RDONLY)
    check("descriptor stays leased", another != fd and another >= 0 and flags(fd) == before)
    _ = external_call["write", Int](signal[1], Pointer(to=byte), Int(1))
    try:
        check("worker finished", loop.finish(job^, "stream.mojo") == before)
    except problem:
        print("FAIL", problem.text)
    check("last worker closed", flags(fd) < 0)
    close_descriptor(another)
    for i in range(2):
        close_descriptor(pair[i])
        close_descriptor(signal[i])


def terminal(mut loop: Loop) raises:
    var master = external_call["posix_openpt", Int32](Int32(2) | O_NOCTTY)
    if master < 0 or external_call["grantpt", Int32](master) != 0 or external_call["unlockpt", Int32](master) != 0:
        raise Error("opening terminal")
    set_cloexec(master)
    var name = external_call["ptsname", Pointer[UInt8, MutUnsafeAnyOrigin]](master)
    var fd = external_call["open", Int32, num_fixed_args=2](name, Int32(2) | O_NOCTTY | O_CLOEXEC)
    var reader = stream(fd, False)
    var before = flags(fd)
    check("tty", external_call["isatty", Int32](fd) == 1 and not takeBytes(loop, reader))
    var pending = waitRead(loop, reader)
    _ = external_call["write", Int](master, "tty\n".as_bytes().unsafe_ptr(), Int(4))
    finish(loop, pending^)
    var value = takeBytes(loop, reader)
    check("tty input", value and len(value.value()) == 4 and value.value()[1] == 116)
    closePort(loop, reader)
    check("tty flags", flags(fd) == before)
    close_descriptor(fd)
    close_descriptor(master)


def main():
    section("own")
    var loop = Loop()
    try:
        borrowed(loop)
        interrupt(loop)
        transfer(loop)
        holding(loop)
        terminal(loop)
    except error:
        print("FAIL", error)
    check("no outstanding wait", loop.waiting == 0)
    try:
        loop^.end()
    except problem:
        print("FAIL", problem.text)
