# Each work item owns the arguments of one blocking call until the pool returns its result.
from tsonic_runtime.loop import Loop
from tsonic_runtime.task import Pending, Work
from .copy import CopyPolicy
from . import (
    accessPath, changeMode, changeOwner, changeTimes, copyContents, directoryKinds, fileSystemNumbers, listFolder, makeFolder,
    makeHardLink, makeLink, makeTemporary, readBytes, readLink, readText, removeEntry, removeFile,
    removeFolder, renameEntry, statNumbers, statOptional, truncateFile, writeBytes, writeText,
)


@fieldwise_init
struct _Path[R: Deinitable & Movable, action: def(String) raises thin -> R](Work):
    comptime Result = Self.R
    var path: String

    def run(deinit self) raises -> Self.Result:
        return Self.action(self.path)


@fieldwise_init
struct _Pair[A: Deinitable & Movable, R: Deinitable & Movable, action: def(String, A) raises thin -> R](Work):
    comptime Result = Self.R
    var path: String
    var value: Self.A

    def run(deinit self) raises -> Self.Result:
        return Self.action(self.path, self.value)


def statNumbersTask(mut loop: Loop, path: String, follow: Bool) -> Pending[Array[Int64, 4]]:
    return loop.work(_Pair[Bool, Array[Int64, 4], statNumbers](path, follow))


@fieldwise_init
struct _StatOptional(Work):
    comptime Result = Optional[Array[Int64, 4]]
    var path: String
    var follow: Bool
    var required: Bool

    def run(deinit self) raises -> Self.Result:
        return statOptional(self.path, self.follow, self.required)


def statOptionalTask(mut loop: Loop, path: String, follow: Bool, required: Bool) -> Pending[Optional[Array[Int64, 4]]]:
    return loop.work(_StatOptional(path, follow, required))


def readBytesTask(mut loop: Loop, path: String) -> Pending[List[UInt8]]:
    return loop.work(_Path[List[UInt8], readBytes](path))


def readTextTask(mut loop: Loop, path: String, encoding: String) -> Pending[String]:
    return loop.work(_Pair[String, String, readText](path, encoding))


@fieldwise_init
struct _WriteBytes(Work):
    comptime Result = NoneType
    var path: String
    var data: List[UInt8]
    var append: Bool

    def run(deinit self) raises -> Self.Result:
        return writeBytes(self.path, Span(self.data), self.append)


def writeBytesTask(mut loop: Loop, path: String, var data: List[UInt8], append: Bool) -> Pending[NoneType]:
    return loop.work(_WriteBytes(path, data^, append))


@fieldwise_init
struct _WriteText(Work):
    comptime Result = NoneType
    var path: String
    var data: String
    var append: Bool

    def run(deinit self) raises -> Self.Result:
        return writeText(self.path, self.data, self.append)


def writeTextTask(mut loop: Loop, path: String, data: String, append: Bool) -> Pending[NoneType]:
    return loop.work(_WriteText(path, data, append))


def copyContentsTask(mut loop: Loop, source: String, target: String) -> Pending[NoneType]:
    return loop.work(_Pair[String, NoneType, copyContents](source, target))


def makeFolderTask(mut loop: Loop, path: String, parents: Bool) -> Pending[Optional[String]]:
    return loop.work(_Pair[Bool, Optional[String], makeFolder](path, parents))


def makeTemporaryTask(mut loop: Loop, prefix: String) -> Pending[String]:
    return loop.work(_Path[String, makeTemporary](prefix))


def listFolderTask(mut loop: Loop, path: String) -> Pending[List[String]]:
    return loop.work(_Path[List[String], listFolder](path))


def renameEntryTask(mut loop: Loop, source: String, target: String) -> Pending[NoneType]:
    return loop.work(_Pair[String, NoneType, renameEntry](source, target))


def makeLinkTask(mut loop: Loop, target: String, path: String) -> Pending[NoneType]:
    return loop.work(_Pair[String, NoneType, makeLink](target, path))


def removeFileTask(mut loop: Loop, path: String) -> Pending[NoneType]:
    return loop.work(_Path[NoneType, removeFile](path))


@fieldwise_init
struct _RemoveEntry(Work):
    comptime Result = NoneType
    var path: String
    var force: Bool
    var recursive: Bool

    def run(deinit self) raises -> Self.Result:
        return removeEntry(self.path, self.force, self.recursive)


def removeEntryTask(mut loop: Loop, path: String, force: Bool, recursive: Bool) -> Pending[NoneType]:
    return loop.work(_RemoveEntry(path, force, recursive))


def accessPathTask(mut loop: Loop, path: String, mode: UInt32) -> Pending[NoneType]:
    return loop.work(_Pair[UInt32, NoneType, accessPath](path, mode))


def changeModeTask(mut loop: Loop, path: String, mode: UInt32) -> Pending[NoneType]:
    return loop.work(_Pair[UInt32, NoneType, changeMode](path, mode))


@fieldwise_init
struct _ChangeOwner(Work):
    comptime Result = NoneType
    var path: String
    var uid: Int32
    var gid: Int32
    var follow: Bool

    def run(deinit self) raises -> Self.Result:
        return changeOwner(self.path, self.uid, self.gid, self.follow)


def changeOwnerTask(mut loop: Loop, path: String, uid: Int32, gid: Int32, follow: Bool) -> Pending[NoneType]:
    return loop.work(_ChangeOwner(path, uid, gid, follow))


@fieldwise_init
struct _ChangeTimes(Work):
    comptime Result = NoneType
    var path: String
    var atime: Float64
    var mtime: Float64
    var follow: Bool

    def run(deinit self) raises -> Self.Result:
        return changeTimes(self.path, self.atime, self.mtime, self.follow)


def changeTimesTask(mut loop: Loop, path: String, atime: Float64, mtime: Float64, follow: Bool) -> Pending[NoneType]:
    return loop.work(_ChangeTimes(path, atime, mtime, follow))


def makeHardLinkTask(mut loop: Loop, path: String, destination: String) -> Pending[NoneType]:
    return loop.work(_Pair[String, NoneType, makeHardLink](path, destination))


def readLinkTask(mut loop: Loop, path: String) -> Pending[String]:
    return loop.work(_Path[String, readLink](path))


def removeFolderTask(mut loop: Loop, path: String) -> Pending[NoneType]:
    return loop.work(_Path[NoneType, removeFolder](path))


def truncateFileTask(mut loop: Loop, path: String, length: Int64) -> Pending[NoneType]:
    return loop.work(_Pair[Int64, NoneType, truncateFile](path, length))


def fileSystemNumbersTask(mut loop: Loop, path: String) -> Pending[Array[Int64, 7]]:
    return loop.work(_Path[Array[Int64, 7], fileSystemNumbers](path))


@fieldwise_init
struct DirectoryPage(Movable):
    var _names: List[String]
    var _kinds: List[UInt8]

    def takeNames(mut self) -> List[String]:
        var names = self._names^
        self._names = []
        return names^

    def takeKinds(mut self) -> List[UInt8]:
        var kinds = self._kinds^
        self._kinds = []
        return kinds^


def _scan(path: String) raises -> DirectoryPage:
    var kinds = List[UInt8]()
    var names = directoryKinds(path, kinds)
    return DirectoryPage(names^, kinds^)


def directoryTask(mut loop: Loop, path: String) -> Pending[DirectoryPage]:
    return loop.work(_Path[DirectoryPage, _scan](path))


@fieldwise_init
struct _CopyTree(Work):
    comptime Result = NoneType
    var source: String
    var target: String
    var policy: CopyPolicy

    def run(deinit self) raises -> Self.Result:
        return self.policy.run(self.source, self.target)


def cpNative(
    mut loop: Loop, source: String, target: String, recursive: Bool, follow: Bool,
    force: Bool, error_on_exist: Bool, timestamps: Bool, verbatim: Bool,
) -> Pending[NoneType]:
    var policy = CopyPolicy(recursive, follow, force, error_on_exist, timestamps, verbatim)
    return loop.work(_CopyTree(source, target, policy^))
