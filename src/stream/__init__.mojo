struct Defaults(Defaultable, Movable):
    var bytes: UInt32
    var objects: UInt32

    def __init__(out self):
        self.bytes = 65536
        self.objects = 16


def hostGetDefaultHighWaterMark(mut defaults: Defaults, objectMode: Bool) -> UInt32:
    return defaults.objects if objectMode else defaults.bytes


def hostSetDefaultHighWaterMark(mut defaults: Defaults, objectMode: Bool, value: UInt32):
    if objectMode:
        defaults.objects = value
    else:
        defaults.bytes = value
