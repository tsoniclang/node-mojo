from std.memory import ArcPointer
from .hash import Hash, Hmac
from .transform import Transform
from .signing import Signing
from .handles import NativeCryptoKey


@fieldwise_init
struct HashHandle(ImplicitlyCopyable, Identifiable):
    var state: ArcPointer[Hash]

    def __is__(self, other: Self) -> Bool:
        return self.state is other.state


@fieldwise_init
struct HmacHandle(ImplicitlyCopyable, Identifiable):
    var state: ArcPointer[Hmac]

    def __is__(self, other: Self) -> Bool:
        return self.state is other.state


@fieldwise_init
struct CipherHandle(ImplicitlyCopyable, Identifiable):
    var state: ArcPointer[Transform]

    def __is__(self, other: Self) -> Bool:
        return self.state is other.state


@fieldwise_init
struct DecipherHandle(ImplicitlyCopyable, Identifiable):
    var state: ArcPointer[Transform]

    def __is__(self, other: Self) -> Bool:
        return self.state is other.state


@fieldwise_init
struct SignHandle(ImplicitlyCopyable, Identifiable):
    var state: ArcPointer[Signing]

    def __is__(self, other: Self) -> Bool:
        return self.state is other.state


@fieldwise_init
struct VerifyHandle(ImplicitlyCopyable, Identifiable):
    var state: ArcPointer[Signing]

    def __is__(self, other: Self) -> Bool:
        return self.state is other.state


@fieldwise_init
struct KeyObjectHandle(ImplicitlyCopyable, Identifiable):
    var value: NativeCryptoKey

    def __is__(self, other: Self) -> Bool:
        return self.value is other.value
