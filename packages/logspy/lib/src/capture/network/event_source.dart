import '../../core/ids.dart';
import '../../core/runtime.dart';
import '../../format/text.dart';
import '../../model/eventsource_entry.dart';

/// Handle for recording messages on one SSE (`EventSource`) stream.
///
/// Safe and cheap: every method catches internal errors and never alters the
/// app's stream.
class LogSpyEventSourceCall {
  LogSpyEventSourceCall._(this._runtime, this._entry);

  final LogSpyRuntime _runtime;
  final LogSpyEventSourceEntry _entry;
  int _seq = 0;
  bool _closed = false;

  /// Records that the SSE stream connected (HTTP status, typically 200).
  void open({int status = 200, Iterable<MapEntry<String, String>> responseHeaders = const []}) {
    if (_closed) return;
    _runtime.safely(() {
      _entry
        ..status = status
        ..statusText = 'OK'
        ..readyState = 3
        ..responseHeaders.addAll(_runtime.scrubber.headers(responseHeaders));
      _runtime.emitNetwork(_entry);
    });
  }

  /// Records one incoming SSE message.
  void addEvent(String data, {String? id, String? event}) {
    if (_closed) return;
    _runtime.safely(() {
      final seq = ++_seq;
      if (_entry.status == 0) _entry.status = 200;
      final safeData = wellFormed(
        _runtime.scrubber.body(data, url: _entry.url, contentType: 'text/plain') ?? '',
      );
      final msg = LogSpyEventSourceMessage(
        id: id ?? '$seq',
        data: safeData,
        event: event,
        time: DateTime.now(),
      );
      _entry
        ..addMessage(msg)
        ..pending = msg;
      _runtime.emitNetwork(_entry);
      _entry.pending = null;
    });
  }

  /// Marks the SSE stream closed (with optional [error]).
  void close({Object? error}) {
    if (_closed) return;
    _closed = true;
    _runtime.safely(() {
      _entry
        ..endTime = DateTime.now()
        ..readyState = 4;
      if (error != null) {
        _entry.error = wellFormed(_runtime.scrubber.text('$error'));
      }
      _runtime.emitNetwork(_entry);
    });
  }

  /// Starts recording an SSE stream for [url] on [runtime], or returns null
  /// when network capture ignores [url].
  static LogSpyEventSourceCall? start(
    LogSpyRuntime runtime, {
    required Uri url,
    String source = 'sse',
    Iterable<MapEntry<String, String>> headers = const [],
  }) {
    if (!runtime.network.wants(url)) return null;
    final safeUrl = runtime.scrubber.url(url);
    final entry = LogSpyEventSourceEntry(
      id: randomId(),
      url: safeUrl,
      startTime: DateTime.now(),
      source: source,
      requestHeaders: runtime.scrubber.headers(headers),
    );
    runtime.emitNetwork(entry);
    return LogSpyEventSourceCall._(runtime, entry);
  }
}
