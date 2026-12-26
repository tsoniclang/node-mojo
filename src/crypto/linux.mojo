from std.ffi import external_call
from ..system.errors import EINTR, errno, failure


def fill_random(to: Span[mut=True, UInt8, _]) raises:
    var done = 0
    while done < len(to):
        var found = external_call["getrandom", Int](to.unsafe_ptr().unsafe_offset(done), len(to) - done, UInt32(0))
        if found > 0:
            done += found
        else:
            var code = errno()
            if code != EINTR:
                raise failure("getrandom", code)
