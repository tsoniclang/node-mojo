from ..system.descriptor import close_descriptor


@fieldwise_init
struct Descriptor(Movable):
    var fd: Int32

    def __deinit__(deinit self):
        if self.fd >= 0:
            close_descriptor(self.fd)

    def take(mut self) -> Int32:
        var result = self.fd
        self.fd = -1
        return result

    def close(mut self):
        if self.fd >= 0:
            close_descriptor(self.take())
