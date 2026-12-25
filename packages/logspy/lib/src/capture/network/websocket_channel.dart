import 'dart:async';

import 'package:stream_channel/stream_channel.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../core/ids.dart';
import '../../core/runtime.dart';
import '../../format/text.dart';
import '../../model/websocket_entry.dart';
import '../../platform/platform.dart' as platform;
import '../../protocol/atoms.dart';
import 'body_limit.dart';

/// A [WebSocketChannel] that records its messages in LOGSPY.
///
/// ```dart
/// final url = Uri.parse('wss://example.com/live');
/// final channel = LogSpyWebSocketChannel(WebSocketChannel.connect(url), url: url);
/// ```
///
/// Everything passes through unchanged. The socket is one request row with one
/// update for each message. Text is redacted and cut at [maxTextLength]
/// characters, binary data shows only its size, and at most
/// [maxMessagesPerSecond] messages a second are recorded.
///
/// Received messages are seen only while you listen to [stream]. The row shows
/// as open once you await [ready] or a message passes: LOGSPY does not listen
/// to [ready] itself, so a failed connection surfaces as it did before.
///
/// When LOGSPY is off this only forwards to the channel it wraps.
class LogSpyWebSocketChannel extends StreamChannelMixin<dynamic> implements WebSocketChannel {
  /// Wraps [channel], which connects to [url].
  LogSpyWebSocketChannel(WebSocketChannel channel, {required Uri url}) : _inner = channel {
    _log = _SocketLog.start(url);
  }

  /// Longest recorded text message.
  static const int maxTextLength = 20000;

  /// Most messages recorded in one second, for one socket.
  static const int maxMessagesPerSecond = 50;

  final WebSocketChannel _inner;
  _SocketLog? _log;

  @override
  late final Stream<dynamic> stream = _wrapStream();

  @override
  // The app closes it, through the wrapper.
  // ignore: close_sinks
  late final WebSocketSink sink = _wrapSink();

  @override
  late final Future<void> ready = _wrapReady();

  @override
  String? get protocol => _inner.protocol;

  @override
  int? get closeCode => _inner.closeCode;

  @override
  String? get closeReason => _inner.closeReason;

  Stream<dynamic> _wrapStream() {
    final log = _log;
    if (log == null) return _inner.stream;
    return _inner.stream.transform(
      StreamTransformer<dynamic, dynamic>.fromHandlers(
        handleData: (data, sink) {
          log.message(data, sent: false);
          sink.add(data);
        },
        handleError: (error, stack, sink) {
          log.failed(error);
          sink.addError(error, stack);
        },
        handleDone: (sink) {
          log.closed(_inner.closeCode, _inner.closeReason);
          sink.close();
        },
      ),
    );
  }

  WebSocketSink _wrapSink() {
    final log = _log;
    return log == null ? _inner.sink : _LogSpySink(_inner.sink, log);
  }

  Future<void> _wrapReady() {
    final log = _log;
    if (log == null) return _inner.ready;
    return _inner.ready.then(
      (_) => log.opened(),
      onError: (Object error, StackTrace stack) {
        log.failed(error);
        Error.throwWithStackTrace(error, stack);
      },
    );
  }
}

class _LogSpySink implements WebSocketSink {
  _LogSpySink(this._inner, this._log);

  final WebSocketSink _inner;
  final _SocketLog _log;

  @override
  void add(Object? data) {
    _inner.add(data);
    _log.message(data, sent: true);
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) => _inner.addError(error, stackTrace);

  @override
  Future<dynamic> addStream(Stream<dynamic> stream) => _inner.addStream(
        stream.map((data) {
          _log.message(data, sent: true);
          return data;
        }),
      );

  @override
  Future<dynamic> close([int? closeCode, String? closeReason]) {
    final closing = _inner.close(closeCode, closeReason);
    _log.closed(closeCode, closeReason);
    return closing;
  }

  @override
  Future<dynamic> get done => _inner.done;
}

/// The recording side. No method throws.
class _SocketLog {
  _SocketLog(this.runtime, this.entry, this.address);

  static _SocketLog? start(Uri url) {
    final runtime = LogSpyRuntime.instance;
    if (runtime == null) return null;
    try {
      final capture = runtime.capture;
      final text = url.toString();
      if (!capture.network ||
          runtime.endpoints.owns(url) ||
          capture.ignoreUrls.any(text.contains)) {
        return null;
      }
      // On Android, iOS and desktop the upgrade request goes through
      // dart:io; claim it so it is not a second row.
      if (!platform.isWeb && capture.ioHttpClient) {
        runtime.network.claim(
          'GET',
          Uri(
            scheme: url.isScheme('wss') ? 'https' : 'http',
            userInfo: url.userInfo,
            host: url.host,
            port: url.port,
            path: url.path,
            query: url.query,
            fragment: url.fragment,
          ),
        );
      }
      final log = _SocketLog(
        runtime,
        LogSpyWebSocketEntry(
          id: randomId(),
          url: runtime.scrubber.url(url),
          startTime: runtime.network.now(),
        )..readyState = 0,
        text,
      );
      log._emit();
      return log;
    } catch (error) {
      runtime.diagnostics.warn('WebSocket not recorded: $error');
      return null;
    }
  }

  final LogSpyRuntime runtime;
  final LogSpyWebSocketEntry entry;

  // As the app wrote it, for the limit of this URL.
  final String address;

  bool _shown = false;
  bool _closed = false;
  int _seq = 0;
  DateTime? _windowStart;
  int _inWindow = 0;
  int _skipped = 0;
  Timer? _skipTimer;

  void _emit({bool finishing = false}) {
    if (runtime.accepting) _shown = true;
    // A socket that never showed must not appear just because it ended.
    runtime.emitNetwork(entry, finishing: finishing && _shown);
  }

  void opened() => runtime.safely(() {
        if (_closed || entry.status != 0) return;
        entry
          ..status = 101
          ..statusText = 'Switching Protocols'
          ..readyState = 1
          ..endTime = runtime.network.now();
        _emit();
      });

  void message(Object? data, {required bool sent}) => runtime.safely(() {
        if (_closed || !runtime.accepting) return;
        final now = runtime.network.now();
        final start = _windowStart;
        if (start == null || now.difference(start) >= const Duration(seconds: 1)) {
          _reportSkipped();
          _windowStart = now;
          _inWindow = 0;
        }
        if (_inWindow >= LogSpyWebSocketChannel.maxMessagesPerSecond) {
          _skipped++;
          _skipTimer ??= Timer(
            const Duration(seconds: 1) - now.difference(_windowStart!),
            () => runtime.safely(_reportSkipped),
          );
          return;
        }
        _inWindow++;
        // Opened before the tester's choice was known, and the choice was no.
        // Tracking is on now, so the socket shows, without what came before.
        if (entry.dropped) {
          entry
            ..dropped = false
            ..clearMessages();
        }
        _record(_describe(data), sent: sent, binary: data is List<int>);
      });

  String _describe(Object? data) {
    if (data is List<int>) return '[binary ${data.length} bytes]';
    final text = data is String ? data : safeToString(data);
    final limit = LogSpyBodyLimit(runtime.capture, address);
    final over = utf8Length(text) > limit.max;
    if (over && limit.preview == 0) return '(text, ${text.length} chars, over the limit)';
    var safe = runtime.scrubber.body(
      over ? dropLastRun(utf8Prefix(text, limit.max)) : text,
      url: entry.url,
    )!;
    if (over) safe = utf8Prefix(safe, limit.preview);
    const max = LogSpyWebSocketChannel.maxTextLength;
    final long = safe.length > max;
    if (long) safe = cutText(safe, max);
    return wellFormed(over || long ? '$safe… (cut)' : safe);
  }

  void _record(String data, {required bool sent, bool binary = false}) {
    final message = LogSpyWebSocketMessage(
      seq: ++_seq,
      sent: sent,
      data: data,
      time: runtime.network.now(),
      binary: binary,
    );
    entry
      ..addMessage(message)
      ..pending = message
      ..status = 200
      ..statusText = 'OK'
      ..readyState = 4
      ..endTime = message.time;
    try {
      _emit();
    } finally {
      entry.pending = null;
    }
  }

  void _reportSkipped() {
    _skipTimer?.cancel();
    _skipTimer = null;
    final count = _skipped;
    if (count == 0 || !runtime.accepting) return;
    _skipped = 0;
    _record('($count messages skipped)', sent: false);
  }

  void failed(Object error) => runtime.safely(() {
        if (_closed) return;
        entry
          ..error = runtime.scrubber.text(safeToString(error))
          ..statusText = 'WebSocket Error'
          ..readyState = 4
          ..endTime = runtime.network.now();
        _emit(finishing: true);
      });

  void closed(int? code, String? reason) => runtime.safely(() {
        if (_closed) return;
        _reportSkipped();
        _closed = true;
        entry
          ..closeCode = code ?? 1005
          ..closeReason = reason == null || reason.isEmpty ? null : runtime.scrubber.text(reason);
        if (entry.error == null) entry.statusText = entry.closeReason ?? 'Connection Closed';
        entry
          ..readyState = 4
          ..endTime = runtime.network.now();
        _emit(finishing: true);
      });
}
