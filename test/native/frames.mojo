from std.ffi import external_call
from tsonic_native.node_mojo.system.write import MSG_NOSIGNAL
from check import section, check
from tsonic_native.node_mojo.worker_threads.descriptor import Descriptor
from tsonic_native.node_mojo.worker_threads.frames import Endpoint, Incoming, Outgoing, socket_pair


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
        check("kind", incoming.header[0] == 2)
        check("byte ownership", incoming.data == payload)
    var partial = Incoming()
    put(source.fd, Span(packet.bytes)[:2])
    source.close()
    try:
        _ = partial.receive(sink)
        raise Error("accepted a truncated frame")
    except error:
        check("truncated", String(error).startswith("ERR_MESSAGE_PORT_CLOSED:"))


def pressure() raises:
    var endpoints = socket_pair()
    var port = socket_pair()
    var source = Endpoint(endpoints[0], 1)
    var sink = Descriptor(endpoints[1])
    var peer = Descriptor(port[1])
    var bytes = List[UInt8](length=2_097_152, fill=4)
    bytes[5] = 7
    var packet = Outgoing(2, Span(bytes))
    packet.attachment = Descriptor(port[0])
    check("partial write", source.enqueue(packet^))
    check("queued write", not source.enqueue(Outgoing(1, "ok".as_bytes())))
    var incoming = Incoming()
    while incoming.receive(sink) == 0:
        _ = source.flush()
    check("large frame", incoming.data == bytes)
    check("released writer", source.flush())
    check("one attachment", incoming.attachment.fd >= 0)
    var flags = external_call["fcntl", Int32, num_fixed_args=2](incoming.attachment.fd, Int32(1))
    check("private port", flags >= 0 and (flags & 1) == 1)
    var next = Incoming()
    check("after large frame", next.receive(sink) == 1 and next.attachment.fd == -1)
    check("ordered next", String(from_utf8=Span(next.data)) == "ok")
    var returns = Outgoing(1, "yes".as_bytes())
    check("reply", returns.flush(incoming.attachment) == 1)
    var response = Incoming()
    check("transferred live", response.receive(peer) == 1)
    check("message", String(from_utf8=Span(response.data)) == "yes")


def interrupted() raises:
    var endpoints = socket_pair()
    var port = socket_pair()
    var source = Descriptor(endpoints[0])
    var peer = Descriptor(port[1])
    var write = Outgoing(1, "x".as_bytes())
    write.attachment = Descriptor(port[0])
    var sink = Descriptor(endpoints[1])
    sink.close()
    check("interrupted transfer", write.flush(source) < 0)
    check("no byte sent", write.sent == 0 and write.attachment.fd == port[0])
    write.attachment.close()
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


def queued_transfer() raises:
    var endpoints = socket_pair()
    var port = socket_pair()
    var source = Endpoint(endpoints[0], 1)
    var sink = Descriptor(endpoints[1])
    var peer = Descriptor(port[1])
    var bytes = List[UInt8](length=2_097_152, fill=4)
    check("blocked", source.enqueue(Outgoing(2, Span(bytes))))
    var packet = Outgoing(1, "deferred".as_bytes())
    packet.attachment = Descriptor(port[0])
    check("queued", not source.enqueue(packet^))
    sink.close()
    check("peer closed", source.flush() and source.peer_ended)
    var end = Incoming()
    check("queue retired", end.receive(peer) < 0)


def main() raises:
    section("own")
    splits()
    pressure()
    interrupted()
    reset()
    queued_transfer()
