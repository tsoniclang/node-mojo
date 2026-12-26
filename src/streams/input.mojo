# The caller holds the bytes. No input pointer outlives a pull.
struct CodecInput(Defaultable, Movable):
    var offset: Int
    var final: Bool
    var pending: Bool
    var ended: Bool
    var failure: String

    def __init__(out self):
        self.offset = 0
        self.final = False
        self.pending = False
        self.ended = False
        self.failure = ""

    def ready(self) raises -> Bool:
        if self.failure:
            raise Error(self.failure)
        return self.pending

    def begin(mut self, size: Int, finish: Bool) raises:
        if self.ready():
            raise Error("Still processing the previous input")
        if self.ended:
            if size:
                self.fail("Unexpected bytes after compressed data")
                raise Error(self.failure)
            return
        self.offset = 0
        self.final = finish
        self.pending = finish or size > 0

    def consumed(mut self, ended: Bool):
        self.pending = False
        self.ended = ended

    def fail(mut self, message: String):
        self.failure = message
        self.consumed(True)
