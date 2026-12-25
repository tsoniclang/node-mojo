from ..console.pipe import write_all
from ..system.errors import failure


def reportWarning(message: String, name: String) raises:
    var text = name + ": " + message + "\n"
    var code = write_all(2, text.as_bytes())
    if code:
        raise failure("write", code)
