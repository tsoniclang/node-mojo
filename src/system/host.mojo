from std.sys.info import CompilationTarget
from .errno import errno_count, errno_row
from .signals import signal_count, signal_row


def linux() -> Bool:
    return CompilationTarget.is_linux()


def errorRows(mut names: List[String], mut values: List[Int32]):
    var count = errno_count()
    var labels = List[String](capacity=count)
    var numbers = List[Int32](capacity=count)
    for i in range(count):
        var row = errno_row(i)
        labels.append(String(row[0]))
        numbers.append(row[1])
    names = labels^
    values = numbers^


def signalRows(mut names: List[String], mut values: List[Int32]):
    var count = signal_count()
    var labels = List[String](capacity=count)
    var numbers = List[Int32](capacity=count)
    for i in range(count):
        var row = signal_row(i)
        labels.append(row[0].copy())
        numbers.append(row[1])
    names = labels^
    values = numbers^
