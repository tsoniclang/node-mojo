# Cursor positions count scalars, display positions count terminal columns.
from std.ffi import external_call
from std.sys.info import CompilationTarget
from ..text.bytes import append_utf8, utf8_width, utf8_value


comptime _LC_CTYPE_MASK = Int32(1 if CompilationTarget.is_linux() else 2)


struct Columns(Movable):
    var locale: Int

    def __init__(out self, terminal: Bool):
        self.locale = 0
        if terminal:
            var name = String("C.UTF-8\0")
            self.locale = external_call["newlocale", Int](_LC_CTYPE_MASK, name.as_bytes().unsafe_ptr(), Int(0))

    def __deinit__(deinit self):
        if self.locale:
            external_call["freelocale", NoneType](self.locale)

    def advance(self, column: Int, code: Int, tab: Int) -> Int:
        if code == 9:
            return column + tab - column % tab
        if code < 32:
            return 0 if code == 10 or code == 13 else column
        if code < 127:
            return column + 1
        var prior = Int(0)
        if self.locale:
            prior = external_call["uselocale", Int](self.locale)
        var width = external_call["wcwidth", Int32](UInt32(code))
        if prior:
            _ = external_call["uselocale", Int](prior)
        return column + (Int(width) if width >= 0 else 1)

    def prompt(self, text: String, tab: Int) -> Int:
        var column = 0
        var at = 0
        var bytes = text.as_bytes()
        var escape = False
        while at < len(bytes):
            var width = utf8_width(bytes, at)
            var code = utf8_value(bytes, at, width)
            at += width
            if escape:
                if code != 91 and 64 <= code <= 126:
                    escape = False
            elif code == 27:
                escape = True
            else:
                column = self.advance(column, code, tab)
        return column


struct Edit(Movable):
    var left: List[Int]
    var right: List[Int]
    var entries: List[String]
    var saved: String
    var selected: Int
    var limit: Int
    var unique: Bool
    var escape: Int
    var argument: Int
    var columns: Columns
    var tab: Int

    def __init__(out self, terminal: Bool, tab: Int):
        self.left = []
        self.right = []
        self.entries = []
        self.saved = ""
        self.selected = 0
        self.limit = 0
        self.unique = False
        self.escape = 0
        self.argument = 0
        self.columns = Columns(terminal)
        self.tab = tab

    def contents(self) -> String:
        var out = List[UInt8]()
        for code in self.left:
            append_utf8(code, out)
        for i in range(len(self.right) - 1, -1, -1):
            append_utf8(self.right[i], out)
        return String(unsafe_from_utf8=out)

    def render(self, prompt: String) -> String:
        var column = self.columns.prompt(prompt, self.tab)
        for code in self.left:
            column = self.columns.advance(column, code, self.tab)
        return String("\x1b[1G\x1b[0J", prompt, self.contents(), "\x1b[", column + 1, "G")

    def remember(mut self, text: String):
        self.selected = 0
        self.saved = ""
        if not self.limit or not text:
            return
        if self.entries and self.entries[len(self.entries) - 1] == text:
            return
        if self.unique:
            for i in range(len(self.entries)):
                if self.entries[i] == text:
                    _ = self.entries.pop(i)
                    break
        if len(self.entries) == self.limit:
            _ = self.entries.pop(0)
        self.entries.append(text)

    def select(mut self, movement: Int):
        var next = max(0, min(len(self.entries), self.selected + movement))
        if next == self.selected:
            return
        if self.selected == 0:
            self.saved = self.contents()
        self.selected = next
        self.left.clear()
        self.right.clear()
        var text = self.saved if not next else self.entries[len(self.entries) - next]
        var bytes = text.as_bytes()
        var i = 0
        while i < len(bytes):
            var width = utf8_width(bytes, i)
            self.left.append(utf8_value(bytes, i, width))
            i += width

    def move_cursor(mut self, positions: Int):
        if positions < 0:
            for _ in range(min(-positions, len(self.left))):
                self.right.append(self.left.pop())
        else:
            for _ in range(min(positions, len(self.right))):
                self.left.append(self.right.pop())

    def sequence(mut self, code: Int) -> Bool:
        if self.escape == 1:
            self.escape = 2 if code == 91 or code == 79 else 0
            self.argument = 0
            return False
        if 48 <= code <= 57:
            var limit = max(5, max(len(self.left) + len(self.right), len(self.entries)))
            self.argument = min(limit, self.argument * 10 + code - 48)
            return False
        if code < 64:
            return False
        self.escape = 0
        var steps = max(1, self.argument)
        if code == 65 or code == 66:
            self.select(steps if code == 65 else -steps)
        elif code == 67 or code == 68:
            self.move_cursor(steps if code == 67 else -steps)
        elif code == 72 or (code == 126 and self.argument == 1):
            self.move_cursor(-len(self.left))
        elif code == 70 or (code == 126 and self.argument == 4):
            self.move_cursor(len(self.right))
        elif code == 126 and self.argument == 3 and self.right:
            _ = self.right.pop()
        else:
            return False
        return True

    def key(mut self, code: Int) -> Bool:
        if code == 27:
            self.escape = 1
            return False
        if self.escape:
            return self.sequence(code)
        if code == 8 or code == 127:
            if self.left:
                _ = self.left.pop()
        elif code == 4 and self.right:
            _ = self.right.pop()
        elif code == 1:
            self.move_cursor(-len(self.left))
        elif code == 5:
            self.move_cursor(len(self.right))
        elif code == 2 or code == 6:
            self.move_cursor(-1 if code == 2 else 1)
        elif code == 21:
            self.left.clear()
        elif code == 11:
            self.right.clear()
        elif code == 23:
            while self.left and self.left[len(self.left) - 1] == 32:
                _ = self.left.pop()
            while self.left and self.left[len(self.left) - 1] != 32:
                _ = self.left.pop()
        elif code == 16 or code == 14:
            self.select(1 if code == 16 else -1)
        elif code == 9 or code >= 32:
            self.left.append(code)
        else:
            return False
        return True
