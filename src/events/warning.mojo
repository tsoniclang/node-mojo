from tsonic_runtime.loop import Loop
from .registry import Owner, Message, Warnings


def reportWarning(
    mut loop: Loop, owner: Owner, var message: String, var name: String,
    var code: Optional[String], var detail: Optional[String]
):
    owner.state[].warnings.append(Message(0, message^, name^, code^, detail^))
    if not owner.state[].turn:
        owner.state[].turn = loop.call(0, Warnings(owner.state))
