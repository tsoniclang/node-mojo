# ABI file names shared by the two installed packages.
from std.sys.info import CompilationTarget

comptime _linux = CompilationTarget.is_linux()
comptime Z = "libz.so.1" if _linux else "libz.1.dylib"
comptime BROTLIDEC = "libbrotlidec.so.1" if _linux else "libbrotlidec.1.dylib"
comptime BROTLIENC = "libbrotlienc.so.1" if _linux else "libbrotlienc.1.dylib"
comptime ZSTD = "libzstd.so.1" if _linux else "libzstd.1.dylib"
comptime NGHTTP2 = "libnghttp2.so.14" if _linux else "libnghttp2.14.dylib"
comptime CARES = "libcares.so.2" if _linux else "libcares.2.dylib"
comptime CRYPTO = "libcrypto.so.3" if _linux else "libcrypto.3.dylib"
comptime SSL = "libssl.so.3" if _linux else "libssl.3.dylib"


def icuuc(major: Int) -> String:
    comptime if _linux:
        return String("libicuuc.so.", major)
    else:
        return String("libicuuc.", major, ".dylib")


def icui18n(major: Int) -> String:
    comptime if _linux:
        return String("libicui18n.so.", major)
    else:
        return String("libicui18n.", major, ".dylib")
