from std.sys.info import CompilationTarget
# The imports come from the actual file lists. Use both providers even for shared files.
from std.ffi import ErrNo
from std.memory import ArcPointer


@fieldwise_init
struct Callback(rt_callback.Callback, web_timers_handles.Tick, node_timers_handles.Tick):
    def invoke(self, mut loop: rt_loop.Loop) raises rt_fault.Failure:
        pass

    def end(deinit self, mut loop: rt_loop.Loop) raises rt_fault.Failure:
        pass


def runtime() raises rt_fault.Failure:
    _ = rt_arm.noarm()
    var values = List[Int]()
    _ = rt_block.addressof(values)
    var shared = rt_shared.Shared[Int, False](1)
    rt_count.addowner[False](shared.counts())
    _ = rt_count.leaveowner[False](shared.counts())
    _ = rt_events.Events()
    comptime if CompilationTarget.is_linux():
        _ = rt_futex.Futex()
        node_system_descriptor.close_descriptor(rt_epoll.Epoll.openbell())
    else:
        _ = rt_unfair.Unfair()
        node_system_descriptor.close_descriptor(rt_kqueue.Kqueue.openbell())
    _ = rt_fault.divisor("check")
    _ = rt_frame.closed()
    _ = rt_inbox.Lock()
    _ = rt_list.poplast(values)
    _ = rt_map.OrderedMap[String, Int]()
    _ = rt_mutex.Mutex[Int](1)
    _ = rt_number.magnitude(Int32(-2))
    _ = rt_number_text.textof32(1.0)
    _ = rt_object.noobject()
    var pattern = rt_pattern_create.createpattern("t", "check")
    _ = rt_pattern.matched(pattern, "text", 0)
    _ = rt_pattern_matches.Matches(pattern, "text")
    _ = rt_pattern_reader.digit(UInt32(48))
    _ = rt_pattern_search.after("text".as_bytes(), 0)
    _ = rt_pattern_steps.lineend(10)
    _ = rt_place.lend(values)
    if rt_poller.Watch().known:
        raise rt_fault.Failure("Expected an unarmed descriptor", "modules.mojo")
    _ = rt_pool.Queue()
    _ = rt_position.textstart("text")
    rt_slice.checkindex(0, 1, "check")
    _ = rt_task.Held(1)
    _ = rt_text.truth(True)
    _ = rt_unicode.whitespace(32)
    _ = rt_unknown.absentvalue()


def native_clocks() raises:
    comptime if CompilationTarget.is_linux():
        _ = web_system_linux.start_since_boot()
        _ = node_system_linux.start_since_boot()
    else:
        _ = web_system_macos.start_epoch_ns()
        _ = node_system_macos.start_epoch_ns()


def check_web(mut loop: rt_loop.Loop) raises:
    var state = web_console.ConsoleState()
    web_console.nativeAssert(state, True)
    _ = web_system_write.write_all(1, "".as_bytes())
    _ = web_system_libraries.icuuc(78)
    _ = web_system_clock.monotonic_ns()
    _ = web_date.nativeNow()
    _ = web_text_clock.utc_text(0)
    _ = web_fetch_blob.storeBytes("a".as_bytes(), "")
    var services = web_intl_icu.Services()
    var common = web_intl_icu.common(services)
    _ = web_math.nativeAbs(-2.0)
    var pool = web_fetch_pool.Pool()
    _ = web_network_pool.takeIdle(loop, web_fetch_pool.fetchPool(pool), "https://example.com")
    var input = web_streams_input.CodecInput()
    if input.ready():
        raise Error("Unexpected input")
    var decoder = web_streams_brotli.BrotliDecoder(16384)
    decoder.put([11, 3, 128, 100, 101, 99, 111, 100, 101, 100, 3], True)
    if not decoder.next() or decoder.next():
        raise Error("Brotli output")
    _ = web_network_address.numericAddress("127.0.0.1", 0, 0)
    var header: List[UInt8] = [88, 58, 32, 13]
    if web_network_framing.asciiRun(Span(header), 58) != 1:
        raise Error("Header marker")
    var context = web_network_context.tlsContext(False, False, True, 0x303, 0x304)
    _ = web_system_openssl.OpenSSL()
    _ = web_network_selection.Hello(False, [])
    var sock = web_network_socket.socketOpen(4, False)
    web_network_socket.socketClose(loop, sock)
    _ = web_network_tls.tlsSession(context, False)
    _ = web_number.nativeIsFinite(3.0)
    var timeline = web_performance_clock.Timeline()
    _ = web_performance_clock.nativeCount(web_performance_clock.nativeTimeline(timeline))
    _ = web_streams_compression.nativeCodec(15, False)
    var signal = web_events_wake.nativeSignal(loop)
    web_events_wake.nativeWait(signal).close(loop)
    var report = web_subscriptions_report.Uncaught(None)
    try:
        report^.end(loop)
    except error:
        raise Error(error.text)
    var bytes = List[UInt8]()
    web_text_base64.decode_buffer("AA==".as_bytes(), bytes)
    _ = web_text_cstring.c_string("text".as_bytes())
    var parts: List[List[UInt8]] = [[1], [2]]
    _ = web_text_join.joinBytes(Span(parts))
    var timer = web_timers.nativeSetTimeout(loop, Callback(), 100)
    timer.cancel(loop)
    web_timers_handles.schedule(loop, Callback(), 0, False).cancel(loop)
    web_websocket_lifetime.launch(loop, Callback()).cancel(loop)
    var frame = web_websocket_frames.frame(2, "1".as_bytes(), "1234".as_bytes())
    if len(frame) != 7 or frame[6] != 0:
        raise Error("WebSocket mask")
    var domains = web_url_host.DomainState()
    _ = web_url_host.nativeDomainToAscii(domains, common, "example.com")


def check_node_network(mut loop: rt_loop.Loop) raises:
    var dns_defaults = node_dns_native.Defaults()
    _ = node_dns_channel.Settings()
    _ = node_dns_native.currentResolver(dns_defaults)
    _ = node_http2_frames.provider()
    _ = node_http2_engine.nativeSession(False, 100, 65535)
    var cache = node_http_clock.DateCache()
    if not node_http_clock.httpDate(cache) or not node_text_clock.utc_text(0):
        raise Error("HTTP date")
    var agents = node_http_pool.Globals()
    var agent = node_http_pool.globalPool(agents, False)
    node_network_pool.clearIdle(loop, node_http_pool.idlePool(agent))
    _ = node_network_address.numericAddress("127.0.0.1", 0, 0)
    var header: List[UInt8] = [88, 58, 32, 13]
    if node_network_framing.asciiRun(Span(header), 58) != 1:
        raise Error("Header marker")
    var context = node_network_context.tlsContext(False, False, True, 0x303, 0x304)
    _ = node_system_openssl.OpenSSL()
    _ = node_network_selection.Hello(False, [])
    var sock = node_network_socket.socketOpen(4, False)
    node_network_socket.socketClose(loop, sock)
    _ = node_network_tls.tlsSession(context, False)
    _ = node_tls_handles.prepared(node_tls_handles.SecureContext(context))
    if not node_tls.nativeCiphers():
        raise Error("Missing TLS ciphers")
    if node_tls_peer._quoted("subject") != '\"subject\"':
        raise Error("TLS name encoding")
    var network_defaults = node_net_options.Defaults()
    _ = node_net_options.defaultFamily(network_defaults)


def utilities(uc: node_intl_icu.ICU) raises:
    var store = node_console_state.Store()
    var shared = node_console_state.defaultState(store)
    shared.setCount("items", 7)
    var other = node_console_state.defaultState(store)
    if not (shared is other) or other.count("items").value() != 7:
        raise Error("Console state")
    var input: List[UInt8] = [0x82, 0xA0]
    var legacy = node_util_decoder.converter(uc, "shift_jis", True)
    if node_util_decoder.convert(legacy, Span(input), False) != "あ":
        raise Error("Legacy decoder")


def performance(mut loop: rt_loop.Loop) raises:
    var timeline = node_performance_clock.Timeline()
    var entries = node_performance_clock.nativeTimeline(timeline)
    node_performance_clock.nativeRecord(loop, timeline, "a", "mark", 1.0, 0.0, String("test"))
    if node_performance_clock.nativeDetail(entries, 0).value() != "test":
        raise Error("performance detail")
    var clock = node_perf_hooks_samples.Clock()
    var first = node_perf_hooks_samples.sampleUsage(loop, clock)
    if first.active() != 0.0 or first.idle() != 0.0:
        raise Error("first utilization")
    var samples = node_perf_hooks_samples.Samples()
    samples.record(1023)
    samples.record(2047)
    samples.record(4096)
    samples.record(65535)
    if samples.rank(25.0) != 1023 or samples.rank(50.0) != 2047:
        raise Error("exact percentile")
    if samples.rank(75.0) != 4099 or samples.rank(100.0) != 65535:
        raise Error("bucket bounds")
    var monitor = node_perf_hooks_samples.NativeDelay(10)
    if not monitor.enable(loop) or not monitor.disable(loop):
        raise Error("histogram timer")


def children() raises:
    var args = List[String]()
    comptime if CompilationTarget.is_linux():
        _ = node_child_process_linux.Linux.flags(False)
    else:
        _ = node_child_process_macos.MacOS.flags(False)
    var plan = node_child_process_launch.Plan("true", Span(args), None)
    var child = node_child_process_launch.Process(plan, "/usr/bin:/bin", 1024, 15)
    node_child_process_pump.pump(child, "".as_bytes(), 0)
    _ = node_child_process_system.prepare("echo", Span(args), None)


def host_calls(directory: String) raises:
    _ = node_system_host.linux()
    comptime if CompilationTarget.is_linux():
        _ = node_system_os_linux.processors()
        _ = node_process_linux.executablePath()
        _ = node_fs_watch_linux.start(directory, directory, True)
        _ = node_fs_transfer_linux.fileSystemNumbers(directory)
        _ = node_process_cgroup.hierarchy("", "", False)
    else:
        _ = node_system_os_darwin.processors()
        _ = node_process_darwin.executablePath()
        _ = node_fs_watch_darwin.start(directory, directory, True)
        _ = node_fs_transfer_darwin.fileSystemNumbers(directory)


def files(mut loop: rt_loop.Loop) raises:
    _ = node_fs.pathExists(".")
    _ = node_fs_copy.CopyPolicy(False, True, False, False, node_fs_copy.CopyLinks(False, False))
    _ = node_fs_file.is_folder_mode(0o040000)
    node_fs_handle.FileHandleHandle.open("/dev/null", "r", False, 0).closeSync()
    var directory = node_fs.makeTemporary("tree-")
    var watch = node_fs_inotify.watchOpen(directory, directory, True)
    node_fs_inotify.watchClose(loop, watch)
    host_calls(directory)
    node_fs_tree.remove_tree(directory, False, True)
    node_fs_promises.statNumbersTask(loop, ".", True).close(loop)
    _ = node_fs_tree.parent_of("a/b")


def check_node(mut loop: rt_loop.Loop) raises:
    files(loop)
    performance(loop)
    check_node_network(loop)
    _ = node.supported()
    _ = node_buffer.maxLengthNative()
    _ = node_system_write.write_all(1, "".as_bytes())
    _ = node_system_libraries.icuuc(78)
    _ = node_system_clock.monotonic_ns()
    var callback = rt_callback.Called[Int](Callback(), 0)
    try:
        callback.finish(callback.at, loop)
    except error:
        raise Error(error.text)
    var registration = node_events_transport.nativeTurn(loop, Callback())
    node_events_transport.nativeRefresh(loop, registration)
    node_events_transport.nativeCancel(loop, registration)
    var signal = node_events_wake.nativeSignal(loop)
    node_events_wake.nativeWait(signal).close(loop)
    var source = node_events_registry.Source()
    _ = node_events_signals.SignalSet()
    _ = node_system_signals.signal_count()
    comptime if CompilationTarget.is_linux():
        _ = node_events_linux.SignalSet()
    else:
        _ = node_events_macos.SignalSet()
    node_events_warning.reportWarning(loop, node_events_registry.eventOwner(loop, source), "ok", "check", None, None)
    var services = node_intl_icu.Services()
    var common = node_intl_icu.common(services)
    utilities(common)
    _ = node_os.totalMemory()
    _ = node_process.processNumber()
    _ = node_process_native.isTerminal(1)
    _ = node_process_account.username(0)
    var defaults = node_stream.Defaults()
    _ = node_stream.hostGetDefaultHighWaterMark(defaults, False)
    _ = node_stream_descriptor.Descriptor.inspect(1, False)
    _ = node_stream_native.fileRequest(".", "r", 0, True)
    _ = node_string_decoder.NativeDecoder("utf8")
    _ = node_system_context.workingFolder()
    _ = node_system_errors.terminated("path")
    _ = node_system_descriptor.mode_of(node_system_descriptor.StatBuffer(fill=0))
    var bytes = List[UInt8]()
    node_text_base64.decode_buffer("AA==".as_bytes(), bytes)
    _ = node_text_cstring.c_string("bytes".as_bytes())
    _ = node_text_bytes.utf8_width("bytes".as_bytes(), 0)
    var parts: List[List[UInt8]] = [[1], [2]]
    _ = node_text_join.joinBytes(Span(parts))
    var timer = node_timers.setTimeoutNative(loop, Callback(), 100, False)
    _ = node_timers_tokens.ImmediateHandle(timer.timer)
    node_timers.clearTimeoutNative(loop, timer)
    node_timers_handles.schedule(loop, Callback(), 0, False).cancel(loop)
    node_timers_wait.immediateWait(loop, True).close(loop)
    var domains = node_url_host.DomainState()
    _ = node_url_host.nativeDomainToAscii(domains, common, "example.com")
    _ = node_url_params.URLHandle()


def node_crypto_checks() raises:
    var library = node_system_openssl.OpenSSL()
    var bytes: List[UInt8] = [1, 2, 3]
    if len(node_crypto_functions.digest(library.crypto(), "SHA256", Span(bytes))) != 32:
        raise Error("Digest width")
    var derived = List[UInt8](length=16, fill=0)
    var calls = ArcPointer(node_system_openssl.DigestCalls())
    var kdf = node_crypto_derivation.Derivation(node_crypto_algorithms.digest_type(library.crypto(), calls[].names, "sha256"))
    var salt: List[UInt8] = [4, 5, 6]
    kdf.pbkdf(library.crypto(), Span(bytes), Span(salt), 2, derived)
    _ = node_crypto_kdf.Settings.pbkdf(2, 16, "sha256")
    var details = node_crypto_material.Details("RSA", None, None, None)
    if node_crypto_pkey.family(details) != "RSA":
        raise Error("Key family")
    var key = node_crypto_keys.secret_key(Span(bytes))
    if not (node_crypto_handles.NativeCryptoKey(key.key) is key):
        raise Error("Key identity")
    var hash = node_crypto_state.HashHandle(ArcPointer(node_crypto_hash.Hash(calls, "sha256")))
    if not (node_crypto_state.HashHandle(hash.state) is hash):
        raise Error("Hash identity")
    _ = node_crypto_signing.Signing(calls, "sha256")
    var data = node_crypto_native.randomList(32)
    comptime if CompilationTarget.is_linux():
        node_crypto_linux.fill_random(Span(data))
    else:
        node_crypto_macos.fill_random(Span(data))
    _ = node_crypto_transform.Transform("aes-256-cbc", Span(data), Span(derived), True)


def crypto(mut loop: rt_loop.Loop) raises:
    var subtle = web_crypto_bytes.nativeSubtle()
    if not (web_crypto_handles.NativeSubtleCrypto(subtle.token) is subtle):
        raise Error("Crypto identity")
    _ = web_crypto_cipher.nativeCipher("AES-GCM", List[UInt8](length=12, fill=0), [], 128)
    _ = web_crypto_derive.keyInput("SHA-256", [], [], 1)
    var hash = String("SHA-256")
    var spec = web_crypto_keys.nativeSpec("RSA-OAEP", hash, None, None)
    var public = web_crypto_keys.nativePolicy(spec, "public", True, ["encrypt"])
    var private = web_crypto_keys.nativePolicy(spec, "private", False, ["decrypt"])
    var details = web_crypto_material.Details("RSA-OAEP", hash, None, None)
    if web_crypto_pkey.family(details) != "RSA":
        raise Error("key family")
    var library = web_system_openssl.OpenSSL()
    var secret = web_crypto_keys.nativeSpec("HMAC", hash, None, Int32(256))
    var key: web_crypto_handles.NativeCryptoKey
    try:
        var mac = loop.finish(web_crypto_keys.generateSecret(loop, secret), "MAC key")
        _ = loop.finish(web_crypto_signature.signMac(loop, mac, [1]), "sign")
        var pending = web_crypto_keys.generatePair(loop, public, private, 2048, [1, 0, 1])
        var pair = loop.finish(pending^, "key pair")
        key = web_crypto_keys.publicHandle(pair)
        _ = loop.finish(web_crypto_fields.exportFields(loop, key), "fields")
    except error:
        raise Error(error.text)
    var bytes: List[UInt8] = [1, 2, 3]
    if len(web_crypto_functions.digest(library.crypto(), "SHA256", Span(bytes))) != 32:
        raise Error("Digest width")
    var lookup = library.crypto().get_function[Int]("EVP_get_digestbyname")
    var digest = String("SHA256\0")
    var md = lookup(digest.as_bytes().unsafe_ptr())
    if not md:
        raise Error("Missing digest")
    var derived = List[UInt8](length=16, fill=0)
    var kdf = web_crypto_derivation.Derivation(md)
    var salt: List[UInt8] = [4, 5, 6]
    kdf.pbkdf(library.crypto(), Span(bytes), Span(salt), 2, derived)
    _ = web_crypto_oaep.oaep(library.crypto(), key, [], [42], True)


def intl() raises:
    var state = web_intl_icu.Services()
    var service = web_intl_icu.intl(state)
    var locale = web_intl_tags.canonical(service.get().uc, "en-US")
    _ = web_intl_locale.nativeLanguage(service, locale)
    _ = web_intl_collator.nativeCollator(service, locale, "sort", None)
    _ = web_intl_display.nativeNames(service, locale, "long", "dialect")
    var options = web_intl_patterns.system_zone(service.get(), String("UTC"))
    _ = web_intl_dates.nativeStyle(service, locale, options, "short", "short")
    var items: List[String] = ["one", "two"]
    var result = web_intl_lists.nativeList(service, locale, "conjunction", "long", Span(items))
    if web_intl_parts.nativePartsCount(result) == 0:
        raise Error("Empty list")
    _ = web_intl_numbers.nativeCurrencyDigits(service, "USD")
    _ = web_intl_plurals.nativePluralLocale(service, locale)
    _ = web_intl_relative.nativeRelative(service, locale, "long")
    _ = web_intl_segmenter.nativeSegments(service, locale, "word", "one two")
    web_intl_values.validate_unit("meter")


def compression() raises:
    _ = node_streams_input.CodecInput()
    _ = node_streams_compression.nativeCodec(15, False)
    _ = node_streams_brotli.BrotliDecoder(16384)
    _ = node_zlib_brotli.BrotliEncoder(None, None, None, 16384)
    _ = node_zlib_zstd.ZstdCodec(False, None, 16384)
    _ = node_zlib_codec.Settings("gzip", None, None)
    _ = node_zlib_native.Options("gzip", None, None)
    var bytes = List[UInt8]()
    if node_zlib_crc32.checksum(Span(bytes), 0) != 0:
        raise Error("Empty CRC")


def readline() raises:
    var edit = node_readline_edit.Edit(True, 8)
    if edit.columns.advance(0, 9, 8) != 8 or edit.columns.advance(0, 30028, 8) != 2:
        raise Error("terminal width")
    var editor = node_readline_platform.Editor("> ", True, 100, 8)
    editor.history(2, True)
    var first_byte: List[UInt8] = [0xC3]
    var first = editor.read(first_byte^)
    var rest: List[UInt8] = [0xA9, 13]
    var second = editor.read(rest^)
    if first or len(second) != 1 or second[0] != "é":
        raise Error("split input")
    if editor.write("\n") or not editor.output():
        raise Error("line ending")
    editor.close()
    if not editor.closed():
        raise Error("closing an editor")


def workers() raises:
    _ = node_worker_threads_frames.Incoming()
    _ = node_worker_threads_descriptor.Descriptor(-1)
    comptime if CompilationTarget.is_linux():
        var sockets = node_worker_threads_linux.Linux.pair()
        _ = node_system_worker_linux.Linux.peer(sockets[0])
        node_system_descriptor.close_descriptor(sockets[0])
        node_system_descriptor.close_descriptor(sockets[1])
    else:
        var sockets = node_worker_threads_macos.MacOS.pair()
        _ = node_system_worker_macos.MacOS.peer(sockets[0])
        node_system_descriptor.close_descriptor(sockets[0])
        node_system_descriptor.close_descriptor(sockets[1])
    var first = node_worker_threads_native.pair(-200, -201)
    var other = node_worker_threads_native.partner(first)
    if first is other:
        raise Error("distinct endpoints")
    var id = node_system_worker.Identity()
    if id.pid != 0:
        raise Error("worker number")


def main() raises:
    workers()
    readline()
    children()
    var loop = rt_loop.Loop()
    try:
        var code = Int32(2)
        if not String(ErrNo(code)) or web_system_errno.describe(code) != node_system_errno.describe(code):
            raise Error("system error text")
        try:
            runtime()
        except error:
            raise Error(error.text)
        native_clocks()
        check_web(loop)
        intl()
        check_node(loop)
        crypto(loop)
        node_crypto_checks()
        compression()
    finally:
        try:
            loop^.end()
        except error:
            raise Error(error.text)
    print("== own")
