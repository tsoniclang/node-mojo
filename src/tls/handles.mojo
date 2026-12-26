from ..network.context import NativeContext


struct SecureContext(ImplicitlyCopyable, Identifiable):
    var context: NativeContext

    def __init__(out self, var handle: NativeContext):
        self.context = handle^

    def __is__(self, other: Self) -> Bool:
        return self.context is other.context


def prepared(context: SecureContext) -> NativeContext:
    return context.context
