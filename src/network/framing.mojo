# Stop before the first nonprintable byte or caller-selected marker.
def asciiRun(data: Span[UInt8, _], mark: UInt8) -> UInt32:
    var index = 0
    while index < len(data):
        var byte = data[index]
        if byte < 32 or byte > 126 or byte == mark:
            break
        index += 1
    return UInt32(index)
