# Keep local buffers borrowed. External addresses must designate non-null terminated text.
from std.ffi import external_call


def c_string(buffer: Span[UInt8, _]) -> String:
    var end = 0
    while end < len(buffer) and buffer[end] != 0:
        end += 1
    return String(from_utf8_lossy=buffer[:end])


def copied(address: Int) -> String:
    """A copy of the C text at this address. Bytes that are no UTF-8 become U+FFFD."""
    var start = Pointer[UInt8, ImmUnsafeAnyOrigin](unsafe_from_address=address)
    var length = external_call["strlen", Int](start)
    return String(from_utf8_lossy=Span[UInt8, ImmUnsafeAnyOrigin](unsafe_ptr=start, length=length))
