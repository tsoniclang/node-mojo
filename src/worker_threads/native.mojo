from std.ffi import external_call
from std.memory import ArcPointer
from tsonic_runtime.loop import Loop
from tsonic_runtime.task import Pending
from ..child_process.system import NativeChild, NativePlan, childPipe
from ..stream.native import NativeStream, Stream
from ..system.errors import terminated
from ..system.worker import PARENT, CHANNEL
from .frames import Descriptor, Endpoint, Incoming, Outgoing, initial, socket_pair


@fieldwise_init
struct Extra(Movable):
    var port: Optional[ArcPointer[Endpoint]]


@fieldwise_init
struct MessagePortHandle(ImplicitlyCopyable, Identifiable):
    var wire: ArcPointer[Endpoint]
    var attached: ArcPointer[Extra]

    @staticmethod
    def wrap(endpoint: ArcPointer[Endpoint]) -> Self:
        return Self(endpoint, ArcPointer(Extra(None)))

    @staticmethod
    def open(fd: Int32, key: Int64) -> Self:
        return Self.wrap(ArcPointer(Endpoint(fd, key)))

    def __is__(self, other: Self) -> Bool:
        return self.wire is other.wire


@fieldwise_init
struct BroadcastChannelHandle(ImplicitlyCopyable, Identifiable):
    var reader: MessagePortHandle
    var writer: MessagePortHandle
    var name: ArcPointer[String]

    def __is__(self, other: Self) -> Bool:
        return self.reader is other.reader


struct Service(Defaultable, Movable):
    var parent: Optional[MessagePortHandle]
    var payload: Incoming
    var rooms: List[BroadcastChannelHandle]

    def __init__(out self):
        self.parent = None
        self.payload = Incoming()
        self.rooms = List[BroadcastChannelHandle]()


def parentHandle(mut owner: Service, fd: Int32, key: Int64) raises -> Optional[MessagePortHandle]:
    if fd >= 0:
        owner.parent = MessagePortHandle.open(fd, key)
        owner.payload = initial(owner.parent.value().wire[].descriptor)
    return owner.parent


def dataKind(mut owner: Service) -> Int32:
    return Int32(owner.payload.header[0])


def dataText(mut owner: Service) raises -> String:
    return String(from_utf8=Span(owner.payload.data))


def dataBytes(mut owner: Service) -> List[UInt8]:
    return owner.payload.data.copy()


def pair(left: Int64, right: Int64) raises -> MessagePortHandle:
    var sockets = socket_pair()
    var first = MessagePortHandle.open(sockets[0], left)
    first.attached[].port = ArcPointer(Endpoint(sockets[1], right))
    return first


def partner(first: MessagePortHandle) -> MessagePortHandle:
    return MessagePortHandle.wrap(first.attached[].port.take())


def inherited(plan: NativePlan, sender: MessagePortHandle) raises:
    var channel = sender.wire[].descriptor.fd
    plan.plan[].channel = channel
    ref env = plan.plan[].environment.value()
    env.append(terminated(String(PARENT, "=", external_call["getpid", Int32]())))
    env.append(terminated(String(CHANNEL, "=", channel)))


def streamFor(child: NativeChild, index: Int32) -> NativeStream:
    var stream = childPipe(child, index)
    if stream:
        return stream.take()
    var state = Stream(None, 65536)
    state.opening = False
    state.eof = True
    return NativeStream(ArcPointer(state^))


def endWorker(mut loop: Loop, child: NativeChild) raises:
    if child.child[].fd >= 0:
        loop.interrupt(child.child[].fd)
        _ = child.child[].send(9)
        child.child[].wait()


def keyOf(handle: MessagePortHandle) -> Int64:
    return handle.wire[].key


def portIsClosed(handle: MessagePortHandle) -> Bool:
    return handle.wire[].closing


def peerEnded(handle: MessagePortHandle) -> Bool:
    return handle.wire[].peer_ended


def beginReading(handle: MessagePortHandle) -> Bool:
    if handle.wire[].started or handle.wire[].closing:
        return False
    handle.wire[].started = True
    return True


def finishPort(mut loop: Loop, handle: MessagePortHandle):
    var wire = handle.wire
    if not wire[].closing:
        wire[].closing = True
        loop.interrupt(wire[].descriptor.fd)
        if not wire[].writing:
            wire[].descriptor.close()


def receive(handle: MessagePortHandle) raises -> Int32:
    if not handle.wire[].started or handle.wire[].delivering:
        return 0
    var status = handle.wire[].header.receive(handle.wire[].descriptor)
    handle.wire[].delivering = status == 1
    return status


def readReady(mut loop: Loop, handle: MessagePortHandle) raises -> Pending[NoneType]:
    return loop.readable(handle.wire[].descriptor.fd)


def nextFrame(handle: MessagePortHandle):
    handle.wire[].header = Incoming()
    handle.wire[].delivering = False
    handle.attached[].port = None


def byteMessage(handle: MessagePortHandle) -> Bool:
    return handle.wire[].header.header[0] == 2


def readBytes(handle: MessagePortHandle) -> List[UInt8]:
    return handle.wire[].header.data.copy()


def readText(handle: MessagePortHandle) raises -> String:
    return String(from_utf8=Span(handle.wire[].header.data))


def readPort(handle: MessagePortHandle, key: Int64) -> Optional[MessagePortHandle]:
    if handle.wire[].header.attachment.fd >= 0:
        handle.attached[].port = ArcPointer(Endpoint(handle.wire[].header.attachment.take(), key))
    if handle.attached[].port:
        return MessagePortHandle.wrap(handle.attached[].port.value())
    return None


def _post(
    mut loop: Loop, handle: MessagePortHandle, var frame: Outgoing, port: Optional[Pointer[MessagePortHandle, ImmUnsafeAnyOrigin]]
) raises -> Bool:
    if handle.wire[].closing:
        raise Error("ERR_CLOSED_MESSAGE_PORT: Message port is closed")
    if port:
        ref peer = port.value()[]
        if peer is handle:
            raise Error("ERR_INVALID_TRANSFER_OBJECT: Cannot transfer the sending port")
        if peer.wire[].closing:
            raise Error("ERR_CLOSED_MESSAGE_PORT: Message port is closed")
        var fd = peer.wire[].descriptor.take()
        frame.attachment = Descriptor(fd)
        var pending = False
        try:
            pending = handle.wire[].enqueue(frame^)
        except error:
            ref sending = handle.wire[].sending.value()
            if sending.sent == 0:
                peer.wire[].descriptor = Descriptor(sending.attachment.take())
            else:
                loop.interrupt(fd)
                peer.wire[].closing = True
            handle.wire[].sending = None
            raise error
        loop.interrupt(fd)
        peer.wire[].closing = True
        return pending
    return handle.wire[].enqueue(frame^)


def postBytes(
    mut loop: Loop, handle: MessagePortHandle, data: Span[UInt8, _], port: Optional[Pointer[MessagePortHandle, ImmUnsafeAnyOrigin]]
) raises -> Bool:
    return _post(loop, handle, Outgoing(2, data), port)


def postText(
    mut loop: Loop, handle: MessagePortHandle, data: String, port: Optional[Pointer[MessagePortHandle, ImmUnsafeAnyOrigin]]
) raises -> Bool:
    return _post(loop, handle, Outgoing(1, data.as_bytes()), port)


def postEmpty(handle: MessagePortHandle) raises -> Bool:
    return handle.wire[].enqueue(Outgoing(0, "".as_bytes()))


def writeReady(mut loop: Loop, handle: MessagePortHandle) raises -> Pending[NoneType]:
    return loop.writable(handle.wire[].descriptor.fd)


def flush(handle: MessagePortHandle) raises -> Bool:
    if handle.wire[].descriptor.fd < 0:
        return True
    return handle.wire[].flush()


def joinRoom(mut owner: Service, name: String, first: Int64, second: Int64) raises -> BroadcastChannelHandle:
    var reader = pair(first, second)
    var room = BroadcastChannelHandle(reader, partner(reader), ArcPointer(name.copy()))
    owner.rooms.append(room)
    return room


def channelName(handle: BroadcastChannelHandle) -> String:
    return handle.name[].copy()


def roomReader(handle: BroadcastChannelHandle) -> MessagePortHandle:
    return handle.reader


def roomCount(mut owner: Service) -> UInt32:
    return UInt32(len(owner.rooms))


def roomTarget(
    mut owner: Service, source: BroadcastChannelHandle, index: UInt32
) -> Optional[MessagePortHandle]:
    var peer = owner.rooms[Int(index)]
    if peer is source or peer.name[] != source.name[] or not peer.reader.wire[].started:
        return None
    return peer.writer


def leaveRoom(mut loop: Loop, mut owner: Service, room: BroadcastChannelHandle):
    for index in range(len(owner.rooms)):
        if owner.rooms[index] is room:
            _ = owner.rooms.pop(index)
            finishPort(loop, room.writer)
            return
