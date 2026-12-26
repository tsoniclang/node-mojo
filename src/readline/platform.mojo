from std.memory import ArcPointer
from tsonic_runtime.loop import now
from ..string_decoder import NativeDecoder
from ..text.bytes import utf8_value, utf8_width
from .edit import Edit


def _delimiter(text: String, separator: String, start: Int) -> Int:
    var found = text.find(separator, start)
    return found.value() if found else text.byte_length()


struct Reader(Movable):
    var decoder: NativeDecoder
    var prompt: String
    var terminal: Bool
    var delay: UInt64
    var carriage: Optional[UInt64]
    var line: List[UInt8]
    var edit: Edit
    var display: String
    var ended: Bool

    def __init__(out self, prompt: String, terminal: Bool, delay: UInt32, tab: UInt32):
        self.decoder = NativeDecoder("utf8")
        self.prompt = prompt
        self.terminal = terminal
        self.delay = UInt64(max(UInt32(100), delay)) * 1_000_000
        self.carriage = None
        self.line = []
        self.edit = Edit(terminal, Int(tab))
        self.display = ""
        self.ended = False

    def complete(mut self, mut lines: List[String]):
        if self.terminal:
            var text = self.edit.contents()
            self.edit.remember(text)
            lines.append(text^)
            self.edit.left.clear()
            self.edit.right.clear()
            self.edit.escape = 0
            self.display += "\r\n"
        else:
            lines.append(String(unsafe_from_utf8=self.line))
            self.line.clear()

    def plain(mut self, text: String, final: Bool) -> List[String]:
        var lines = List[String]()
        var bytes = text.as_bytes()
        var at = 0
        if self.carriage and len(bytes) > 0:
            var stamp = self.carriage.take()
            if bytes[0] == 10 and now() - stamp <= self.delay:
                at = 1
        # CR and LF are never continuation bytes in decoded UTF-8.
        var lf = _delimiter(text, "\n", at)
        var cr = _delimiter(text, "\r", at)
        while at < len(bytes):
            var start = at
            at = min(lf, cr)
            if at == len(bytes):
                self.line.extend(bytes[start:at])
                break
            if self.line:
                self.line.extend(bytes[start:at])
                self.complete(lines)
            else:
                lines.append(String(unsafe_from_utf8=bytes[start:at]))
            at += 1
            if cr < at:
                if at == len(bytes):
                    self.carriage = now()
                elif lf == at:
                    at += 1
                cr = _delimiter(text, "\r", at)
            if lf < at:
                lf = _delimiter(text, "\n", at)
        if final:
            if self.line:
                self.complete(lines)
            self.ended = True
        return lines^

    def consume(mut self, text: String, final: Bool) -> List[String]:
        var lines = List[String]()
        if self.ended:
            return lines^
        if not self.terminal:
            return self.plain(text, final)
        var bytes = text.as_bytes()
        var at = 0
        var redraw = False
        while at < len(bytes):
            var width = utf8_width(bytes, at)
            var code = utf8_value(bytes, at, width)
            at += width
            if self.carriage:
                var stamp = self.carriage.take()
                if code == 10 and now() - stamp <= self.delay:
                    continue
            if code == 10 or code == 13:
                if code == 13:
                    self.carriage = now()
                if redraw:
                    self.display += self.edit.render(self.prompt)
                    redraw = False
                self.complete(lines)
            elif code == 3 or (code == 4 and not self.edit.left and not self.edit.right):
                self.ended = True
                break
            elif self.edit.key(code):
                redraw = True
        if redraw:
            self.display += self.edit.render(self.prompt)
        if final:
            if len(self.edit.left) + len(self.edit.right) > 0:
                self.complete(lines)
            self.ended = True
        return lines^

    def read(mut self, data: List[UInt8]) -> List[String]:
        var text = self.decoder.read(Span(data), False)
        return self.consume(text, False)

    def finish(mut self) -> List[String]:
        var data = List[UInt8]()
        var text = self.decoder.read(Span(data), True)
        return self.consume(text, True)


struct Editor(ImplicitlyCopyable, Identifiable):
    var state: ArcPointer[Reader]

    def __init__(out self, prompt: String, terminal: Bool, delay: UInt32, tabSize: UInt32):
        self.state = ArcPointer(Reader(prompt, terminal, delay, tabSize))

    def __is__(self, other: Self) -> Bool:
        return self.state is other.state

    def history(self, size: UInt32, removeDuplicates: Bool):
        self.state[].edit.limit = Int(size)
        self.state[].edit.unique = removeDuplicates

    def read(self, var data: Optional[List[UInt8]]) -> List[String]:
        if not data:
            return self.state[].finish()
        return self.state[].read(data.value())

    def write(self, text: String) -> List[String]:
        return self.state[].consume(text, False)

    def output(self) -> String:
        var result = String()
        swap(result, self.state[].display)
        return result^

    def closed(self) -> Bool:
        return self.state[].ended

    def prompt(self, preserveCursor: Bool):
        ref reader = self.state[]
        if reader.ended:
            return
        if reader.terminal:
            if not preserveCursor:
                reader.edit.move_cursor(-len(reader.edit.left))
            reader.display += reader.edit.render(reader.prompt)
        else:
            reader.display += reader.prompt

    def getPrompt(self) -> String:
        return self.state[].prompt

    def setPrompt(self, text: String):
        self.state[].prompt = text

    def close(self):
        self.state[].ended = True
