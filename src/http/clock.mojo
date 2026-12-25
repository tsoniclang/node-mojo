from ..text.clock import milliseconds_now, utc_text


struct DateCache(Defaultable, Movable):
    var second: Int64
    var text: String

    def __init__(out self):
        self.second = -1
        self.text = ""


def httpDate(mut cache: DateCache) -> String:
    var milliseconds = milliseconds_now()
    var second = milliseconds // 1000
    if second != cache.second or not cache.text:
        cache.text = utc_text(milliseconds)
        cache.second = second
    return cache.text.copy()
