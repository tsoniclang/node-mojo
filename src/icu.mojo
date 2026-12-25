# This ICU installation owns every versioned symbol of one service.
from std.ffi import OwnedDLHandle, RTLD


struct ICU(Movable):
    var library: OwnedDLHandle
    var suffix: String

    def __init__(out self, version: Int) raises:
        self.library = OwnedDLHandle(String("libicuuc.so.", version), RTLD.NOW | RTLD.NODELETE)
        self.suffix = String("_", version)


def load_icu() raises -> ICU:
    for version in range(78, 73, -1):
        try:
            return ICU(version)
        except:
            continue
    raise Error("ERR_ICU_MISSING: domain conversion requires libicuuc.so.74 through .78 (conda package icu)")
