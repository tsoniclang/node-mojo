from .handles import NativeTimer


@fieldwise_init
struct TimeoutHandle(ImplicitlyCopyable, Movable, Identifiable):
    var timer: NativeTimer

    def __is__(self, other: Self) -> Bool:
        return self.timer is other.timer


@fieldwise_init
struct ImmediateHandle(ImplicitlyCopyable, Movable, Identifiable):
    var timer: NativeTimer

    def __is__(self, other: Self) -> Bool:
        return self.timer is other.timer
