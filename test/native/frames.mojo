from tsonic_runtime.loop import Loop
from std.ffi import external_call
from tsonic_native.node_mojo.system.write import MSG_NOSIGNAL
from check import section, check
from tsonic_native.node_mojo.worker_threads.descriptor import Descriptor
from tsonic_native.node_mojo.worker_threads.frames import Endpoint, Incoming, Outgoing, socket_pair, start_with_state, take_state


def put(fd: Int32, data: Span[UInt8, _]) raises:
    var size = external_call["send", Int](fd, data.unsafe_ptr(), len(data), MSG_NOSIGNAL)
    if size != len(data):
        raise Error("short test write")


def splits() raises:
    var endpoints = socket_pair()
    var source = Descriptor(endpoints[0])
    var sink = Descriptor(endpoints[1])
    var payload: List[UInt8] = [1, 0, 255, 4]
    var packet = Outgoing(2, Span(payload))
    for split in range(1, len(packet.bytes)):
        var incoming = Incoming()
        put(source.fd, Span(packet.bytes)[:split])
        check("partial frame", incoming.receive(sink) == 0)
        put(source.fd, Span(packet.bytes)[split:])
        check("complete frame", incoming.receive(sink) == 1)
        check("kind", incoming.bytes[0] == 2)
        check("byte ownership", incoming.data() == payload)
    var partial = Incoming()
    put(source.fd, Span(packet.bytes)[:2])
    source.close()
    try:
        _ = partial.receive(sink)
        raise Error("accepted a truncated frame")
    except error:
        check("truncated", String(error).startswith("ERR_MESSAGE_PORT_CLOSED:"))


def pressure(mut loop: Loop) raises:
    var endpoints = socket_pair()
    var port = socket_pair()
    var source = Endpoint(endpoints[0], 1)
    var sink = Descriptor(endpoints[1])
    var peer = Descriptor(port[1])
    var bytes = List[UInt8](length=2_097_152, fill=4)
    bytes[5] = 7
    var packet = Outgoing(2, Span(bytes))
    var moved = Endpoint(port[0], 2)
    take_state(moved, packet)
    moved.retired()
    check("partial write", source.enqueue(loop, packet^))
    check("queued write", not source.enqueue(loop, Outgoing(1, "ok".as_bytes())))
    var incoming = Incoming()
    while incoming.receive(sink) == 0:
        _ = source.flush(loop)
    check("large frame", incoming.data() == bytes)
    check("released writer", source.flush(loop))
    check("one attachment", len(incoming.rights) == 1)
    var flags = external_call["fcntl", Int32, num_fixed_args=2](incoming.rights[0].fd, Int32(1))
    check("private port", flags >= 0 and (flags & 1) == 1)
    var next = Incoming()
    check("after large frame", next.receive(sink) == 1 and not next.rights)
    check("ordered next", next.text() == "ok")
    var returns = Outgoing(1, "yes".as_bytes())
    check("reply", returns.flush(loop, incoming.rights[0]) == 1)
    var response = Incoming()
    check("transferred live", response.receive(peer) == 1)
    check("message", response.text() == "yes")


def interrupted(mut loop: Loop) raises:
    var endpoints = socket_pair()
    var port = socket_pair()
    var source = Descriptor(endpoints[0])
    var peer = Descriptor(port[1])
    var write = Outgoing(1, "x".as_bytes())
    var moved = Endpoint(port[0], 2)
    take_state(moved, write)
    var sink = Descriptor(endpoints[1])
    sink.close()
    check("interrupted transfer", write.flush(loop, source) < 0)
    check("no byte sent", write.sent == 0 and len(write.rights) == 1 and moved.descriptor.fd == port[0])
    write.rights = []
    moved.retired()
    var end = Incoming()
    check("transfer owner closed", end.receive(peer) == -1)


def reset() raises:
    var endpoints = socket_pair()
    var source = Descriptor(endpoints[0])
    var sink = Descriptor(endpoints[1])
    put(source.fd, "unread".as_bytes())
    sink.close()
    var packet = Incoming()
    check("reset on boundary", packet.receive(source) < 0)
    var split = socket_pair()
    var left = Descriptor(split[0])
    var right = Descriptor(split[1])
    put(left.fd, "unread".as_bytes())
    put(right.fd, "x".as_bytes())
    right.close()
    try:
        _ = packet.receive(left)
        raise Error("accepted a reset in a frame")
    except error:
        check("reset inside a frame", String(error).startswith("ERR_MESSAGE_PORT_CLOSED:"))


def queued_transfer(mut loop: Loop) raises:
    var endpoints = socket_pair()
    var port = socket_pair()
    var source = Endpoint(endpoints[0], 1)
    var sink = Descriptor(endpoints[1])
    var peer = Descriptor(port[1])
    var bytes = List[UInt8](length=2_097_152, fill=4)
    check("blocked", source.enqueue(loop, Outgoing(2, Span(bytes))))
    var packet = Outgoing(1, "deferred".as_bytes())
    var moved = Endpoint(port[0], 2)
    take_state(moved, packet)
    moved.retired()
    check("queued", not source.enqueue(loop, packet^))
    sink.close()
    check("peer closed", source.flush(loop) and source.peer_ended)
    var end = Incoming()
    check("queue retired", end.receive(peer) < 0)


def restore(mut loop: Loop, var port: Endpoint) raises -> Endpoint:
    var pair = socket_pair()
    var writer = Endpoint(pair[0], 8)
    var reader = Descriptor(pair[1])
    var packet = Outgoing(1, "take".as_bytes())
    take_state(port, packet)
    _ = writer.enqueue(loop, packet^)
    port.retired()
    var frame = Incoming()
    while frame.receive(reader) == 0:
        _ = writer.flush(loop)
    check("carrier text", frame.text() == "take")
    return start_with_state(frame, 9)


def input_splits(mut loop: Loop) raises:
    var packet = Outgoing(1, "partial".as_bytes())
    for split in range(1, len(packet.bytes) + 1):
        var pair = socket_pair()
        var sender = Descriptor(pair[0])
        var port = Endpoint(pair[1], 0)
        put(sender.fd, Span(packet.bytes)[:split])
        var status = port.header.receive(port.descriptor)
        check("split status", status == Int32(split == len(packet.bytes)))
        var restored = restore(loop, port^)
        if split < len(packet.bytes):
            put(sender.fd, Span(packet.bytes)[split:])
        check("restored", restored.header.receive(restored.descriptor) == 1)
        check("whole message", restored.header.text() == "partial")
        restored.header.delivered = True
        var again = restore(loop, restored^)
        check("no repeated dispatch", again.header.receive(again.descriptor) == 0)
        sender.close()


def pending_output(mut loop: Loop) raises:
    var pair = socket_pair()
    var sender = Endpoint(pair[0], 1)
    var sink = Descriptor(pair[1])
    var block = List[UInt8](length=4_194_304, fill=9)
    check("blocked output", sender.enqueue(loop, Outgoing(2, Span(block))))
    var nested = socket_pair()
    var inner = Endpoint(nested[0], 2)
    var other = Descriptor(nested[1])
    var queued = Outgoing(1, "queued".as_bytes())
    take_state(inner, queued)
    inner.retired()
    _ = sender.enqueue(loop, queued^)
    _ = sender.enqueue(loop, Outgoing(1, "last".as_bytes()))
    var next = restore(loop, sender^)
    check("still blocked", not next.flush(loop))
    var moved = restore(loop, next^)
    var received = Incoming()
    while received.receive(sink) == 0:
        _ = moved.flush(loop)
    check("complete large message", received.data() == block)
    check("output complete", moved.flush(loop))
    var carrier = Incoming()
    check("queued", carrier.receive(sink) == 1 and carrier.text() == "queued")
    var child = start_with_state(carrier, 3)
    _ = child.enqueue(loop, Outgoing(1, "inner".as_bytes()))
    var hello = Incoming()
    check("nested output port", hello.receive(other) == 1 and hello.text() == "inner")
    var last = Incoming()
    check("last output", last.receive(sink) == 1 and last.text() == "last")


def bad_table(mut loop: Loop) raises:
    var pair = socket_pair()
    var sender = Descriptor(pair[0])
    var reader = Descriptor(pair[1])
    var nested = socket_pair()
    var peer = Descriptor(nested[1])
    var port = Endpoint(nested[0], 2)
    var packet = Outgoing(1, "x".as_bytes())
    take_state(port, packet)
    port.retired()
    packet.bytes[13] = 1
    _ = packet.flush(loop, sender)
    var frame = Incoming()
    try:
        _ = frame.receive(reader)
        raise Error("accepted mismatched table")
    except problem:
        check("table", String(problem).startswith("ERR_INVALID_TRANSFER_OBJECT:"))
    check("released attached descriptor", not frame.rights)
    var end = Incoming()
    var pending = loop.readable(peer.fd)
    try:
        _ = loop.finish(pending^, "released port")
    except failure:
        raise Error(failure.text)
    check("dropped all rights", end.receive(peer) < 0)


def frames(mut loop: Loop) raises:
    section("own")
    splits()
    pressure(loop)
    interrupted(loop)
    reset()
    queued_transfer(loop)
    input_splits(loop)
    pending_output(loop)
    bad_table(loop)


def main() raises:
    var loop = Loop()
    try:
        frames(loop)
    finally:
        try:
            loop^.end()
        except failure:
            raise Error(failure.text)
