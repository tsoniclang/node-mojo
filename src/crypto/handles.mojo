from std.memory import ArcPointer
from .material import Key


@fieldwise_init
struct NativeSubtleCrypto(ImplicitlyCopyable, Identifiable):
    var token: ArcPointer[UInt8]

    def __is__(self, other: Self) -> Bool:
        return self.token is other.token


@fieldwise_init
struct NativeCryptoKey(ImplicitlyCopyable, Identifiable):
    var key: ArcPointer[Key]

    def __is__(self, other: Self) -> Bool:
        return self.key is other.key
