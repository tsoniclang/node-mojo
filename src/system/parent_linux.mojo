from .worker import Parent
from std.ffi import external_call
from .errors import errno, failure


struct Linux(Parent):
    def __init__(out self):
        pass

    def start(mut self, parent: Int32) raises:
        if external_call["prctl", Int32, num_fixed_args=1](Int32(1), Int(9), Int(0), Int(0), Int(0)):
            var code = errno()
            raise failure("prctl", code)

    @staticmethod
    def peer(fd: Int32) -> Int32:
        var values = Array[Int32, 3](fill=0)
        var length = UInt32(12)
        if external_call["getsockopt", Int32](
            fd, Int32(1), Int32(17), values.unsafe_ptr(), Pointer(to=length)
        ) != 0 or length != 12:
            return -1
        return values[0]
