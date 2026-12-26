from .worker import Parent
from std.ffi import external_call


def _ended(context: Int) abi("C"):
    external_call["_exit", NoneType](Int32(1))


# The exit source runs on a system queue, including while the worker
# executes application code without visiting its own event loop.
struct MacOS(Parent):
    var source: Int

    def __init__(out self):
        self.source = 0

    def start(mut self, parent: Int32) raises:
        var kind = external_call["dlsym", Int](Int(-2), "_dispatch_source_type_proc\0".as_bytes().unsafe_ptr())
        if not kind:
            raise Error("Worker parent notifications require DISPATCH_SOURCE_TYPE_PROC")
        var queue = external_call["dispatch_get_global_queue", Int](Int(0), UInt(0))
        var source = external_call["dispatch_source_create", Int](kind, UInt(parent), UInt(0x80000000), queue)
        if not source:
            raise Error("Cannot monitor worker parent")
        self.source = source
        var handler = _ended
        external_call["dispatch_source_set_event_handler_f", NoneType](
            source, Pointer(to=handler).unsafe_bitcast[Int]()[]
        )
        external_call["dispatch_activate", NoneType](source)

    def __deinit__(deinit self):
        if self.source:
            external_call["dispatch_source_cancel", NoneType](self.source)
            external_call["dispatch_release", NoneType](self.source)

    @staticmethod
    def peer(fd: Int32) -> Int32:
        # SOL_LOCAL, LOCAL_PEERPID
        var pid = Int32(-1)
        var length = UInt32(4)
        if external_call["getsockopt", Int32](
            fd, Int32(0), Int32(2), Pointer(to=pid), Pointer(to=length)
        ) != 0 or length != 4:
            return -1
        return pid
