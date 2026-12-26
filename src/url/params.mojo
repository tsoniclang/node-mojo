# Only the program thread enters a method. No reference to the stored fields escapes.
from std.memory import ArcPointer


@fieldwise_init
struct _Parameters(Movable):
    var entries: List[String]
    var changed: Bool


struct URLSearchParamsHandle(ImplicitlyCopyable):
    var _data: ArcPointer[_Parameters]

    def __init__(out self, var entries: List[String]):
        self._data = ArcPointer(_Parameters(entries^, False))

    def count(self) -> UInt32:
        return UInt32(len(self._data[].entries) // 2)

    def name(self, index: UInt32) -> String:
        return self._data[].entries[2 * Int(index)]

    def value(self, index: UInt32) -> String:
        return self._data[].entries[2 * Int(index) + 1]

    def append(self, name: String, value: String):
        var data = self._data
        data[].entries.append(name)
        data[].entries.append(value)
        data[].changed = True

    def replace(self, var entries: List[String], changed: Bool):
        var data = self._data
        data[].entries = entries^
        data[].changed = changed

    def changed(self) -> Bool:
        return self._data[].changed


struct Authority(Movable):
    var scheme: String
    var username: String
    var password: String
    var host: Optional[String]
    var port: Optional[Int32]

    def __init__(
        out self, scheme: String, username: String, password: String, var host: Optional[String], port: Optional[Int32]
    ):
        self.scheme = scheme
        self.username = username
        self.password = password
        self.host = host^
        self.port = port


struct Location(Movable):
    var path: String
    var opaque: Bool
    var query: Optional[String]
    var fragment: Optional[String]
    var entries: List[String]

    def __init__(
        out self, var path: String, opaque: Bool, var query: Optional[String], var fragment: Optional[String],
        var entries: List[String]
    ):
        self.path = path^
        self.opaque = opaque
        self.query = query^
        self.fragment = fragment^
        self.entries = entries^


struct _Parts(Movable):
    var scheme: String
    var username: String
    var password: String
    var host: Optional[String]
    var port: Optional[Int32]
    var path: String
    var opaque: Bool
    var query: Optional[String]
    var fragment: Optional[String]
    var parameters: Optional[URLSearchParamsHandle]

    def __init__(out self):
        self.scheme = ""
        self.username = ""
        self.password = ""
        self.host = None
        self.port = None
        self.path = ""
        self.opaque = False
        self.query = None
        self.fragment = None
        self.parameters = None


struct URLHandle(ImplicitlyCopyable):
    var _data: ArcPointer[_Parts]

    def __init__(out self):
        self._data = ArcPointer(_Parts())

    def scheme(self) -> String:
        return self._data[].scheme

    def username(self) -> String:
        return self._data[].username

    def password(self) -> String:
        return self._data[].password

    def host(self) -> Optional[String]:
        return self._data[].host

    def port(self) -> Optional[Int32]:
        return self._data[].port

    def path(self) -> String:
        return self._data[].path

    def opaque(self) -> Bool:
        return self._data[].opaque

    def query(self) -> Optional[String]:
        return self._data[].query

    def fragment(self) -> Optional[String]:
        return self._data[].fragment

    def parameters(self) -> Optional[URLSearchParamsHandle]:
        return self._data[].parameters

    def attach(self, var entries: List[String]) -> URLSearchParamsHandle:
        var result = URLSearchParamsHandle(entries^)
        self._data[].parameters = result
        return result

    def replace(self, var origin: Authority, var location: Location):
        self.setAuthority(origin^)
        var data = self._data
        swap(data[].path, location.path)
        data[].opaque = location.opaque
        swap(data[].query, location.query)
        swap(data[].fragment, location.fragment)
        if data[].parameters:
            var entries = List[String]()
            swap(entries, location.entries)
            data[].parameters.value().replace(entries^, False)

    def setAuthority(self, var origin: Authority):
        var data = self._data
        swap(data[].scheme, origin.scheme)
        swap(data[].username, origin.username)
        swap(data[].password, origin.password)
        swap(data[].host, origin.host)
        data[].port = origin.port

    def setPath(self, var path: String):
        var data = self._data
        data[].path = path^

    def setQuery(self, var query: Optional[String], var entries: List[String]):
        var data = self._data
        data[].query = query^
        if data[].parameters:
            data[].parameters.value().replace(entries^, False)

    def setFragment(self, var fragment: Optional[String]):
        var data = self._data
        data[].fragment = fragment^
