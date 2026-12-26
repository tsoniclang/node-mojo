struct Defaults(Defaultable, Movable):
    var automatic: Bool
    var limit: Optional[UInt32]

    def __init__(out self):
        self.automatic = True
        self.limit = None


def defaultFamily(mut defaults: Defaults) -> Bool:
    return defaults.automatic


def selectFamily(mut defaults: Defaults, automatic: Bool):
    defaults.automatic = automatic


def defaultLimit(mut defaults: Defaults) -> Optional[UInt32]:
    return defaults.limit


def setLimit(mut defaults: Defaults, limit: UInt32):
    defaults.limit = limit
