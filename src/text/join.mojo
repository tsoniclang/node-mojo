from std.memory import unsafe_memcpy


def joinBytes(parts: Span[List[UInt8], _]) raises -> List[UInt8]:
    var total = 0
    for part in parts:
        total += len(part)
        if total > 4_294_967_295:
            raise Error("ERR_OUT_OF_RANGE: The buffer is too large")
    # Each nonempty source fills one disjoint interval of this fresh allocation.
    var output = List[UInt8](unsafe_uninit_length=total)
    var offset = 0
    for part in parts:
        if len(part):
            unsafe_memcpy(dest=output.unsafe_ptr().unsafe_offset(offset), src=part.unsafe_ptr(), count=len(part))
            offset += len(part)
    return output^
