import 'dart:convert';

import '../../core/ids.dart';
import '../../core/runtime.dart';
import '../../format/redact.dart';
import '../../model/entries.dart';
import '../../protocol/atoms.dart';

/// Turns raw request and response data into panel updates. Shared by the
/// `dart:io` capture, the `package:http` wrapper and add-ons such as
/// `logspy_dio`.
class NetworkRecorder {
  /// Creates a recorder for [runtime].
  NetworkRecorder(this.runtime);

  /// The owning runtime.
  final LogSpyRuntime runtime;

  final Map<String, List<DateTime>> _claims = {};

  /// Whether requests to [url] should be recorded at all.
  bool wants(Uri url) {
    final capture = runtime.config.capture;
    if (!capture.network || runtime.paused) return false;
    if (runtime.endpoints.owns(url)) return false;
    final text = url.toString();
    return !capture.ignoreUrls.any(text.contains);
  }

  /// A higher-level client (Dio, the `http` wrapper) is about to send this
  /// request through `dart:io`; the `dart:io` capture should skip it.
  void claim(String method, Uri url) {
    final key = _key(method, url);
    (_claims[key] ??= []).add(DateTime.now());
  }

  /// Whether a higher-level client already records this request. Consumes
  /// the claim.
  bool takeClaim(String method, Uri url) {
    final key = _key(method, url);
    final list = _claims[key];
    if (list == null || list.isEmpty) return false;
    final cutoff = DateTime.now().subtract(const Duration(seconds: 60));
    list.removeWhere((t) => t.isBefore(cutoff));
    if (list.isEmpty) {
      _claims.remove(key);
      return false;
    }
    list.removeAt(0);
    if (list.isEmpty) _claims.remove(key);
    return true;
  }

  static String _key(String method, Uri url) => '${method.toUpperCase()} ${url.removeFragment()}';

  /// Starts recording a request, or returns null when it should not be
  /// recorded.
  LogSpyNetworkCall? start({
    required String method,
    required Uri url,
    required String source,
    Iterable<MapEntry<String, String>> headers = const [],
    Object? body,
    bool claimIo = false,
  }) {
    if (!wants(url)) return null;
    if (claimIo) claim(method, url);
    final capture = runtime.config.capture;
    final entry = LogSpyNetworkEntry(
      id: randomId(),
      method: method.toUpperCase(),
      url: url,
      startTime: DateTime.now(),
      source: source,
      requestHeaders: redactHeaders(headers, capture.redactHeaders),
      requestBody: describeBody(body,
          contentType: _header(headers, 'content-type'), max: capture.maxBodyBytes),
    );
    runtime.emitNetwork(entry);
    return LogSpyNetworkCall._(this, entry);
  }

  static String? _header(Iterable<MapEntry<String, String>> headers, String name) {
    for (final h in headers) {
      if (h.key.toLowerCase() == name) return h.value;
    }
    return null;
  }

  /// Text for a request or response body.
  static String? describeBody(Object? body, {String? contentType, required int max}) {
    if (body == null) return null;
    if (body is String) {
      return body.length > max ? '(text, ${body.length} chars, over the limit)' : body;
    }
    if (body is List<int>) return describeBytes(body, contentType: contentType, max: max);
    if (body is Map || body is List) {
      try {
        final json = jsonEncode(body);
        return json.length > max ? '(json, ${json.length} chars, over the limit)' : json;
      } catch (_) {
        return safeToString(body);
      }
    }
    if (body is Stream) return '(stream)';
    return safeToString(body);
  }

  /// Text for a byte body: decoded text, a data URL for small images, or a
  /// size note.
  static String describeBytes(List<int> bytes, {String? contentType, required int max}) {
    final type = (contentType ?? '').toLowerCase();
    if (bytes.length > max) return '';
    if (type.startsWith('image/')) {
      if (bytes.length > 512 * 1024) return '(image, ${_size(bytes.length)})';
      final mime = type.split(';').first.trim();
      return 'data:$mime;base64,${base64Encode(bytes)}';
    }
    final textual = type.isEmpty ||
        type.contains('json') ||
        type.contains('text') ||
        type.contains('xml') ||
        type.contains('javascript') ||
        type.contains('urlencoded');
    if (textual) {
      try {
        return utf8.decode(bytes);
      } catch (_) {
        if (type.isNotEmpty) return utf8.decode(bytes, allowMalformed: true);
      }
    }
    return '(binary, ${_size(bytes.length)})';
  }

  static String _size(int bytes) => bytes < 1024
      ? '$bytes B'
      : bytes < 1024 * 1024
          ? '${(bytes / 1024).toStringAsFixed(1)} KB'
          : '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

/// One request being recorded. Every method is safe to call in any order and
/// more than once; only the first [complete] or [fail] counts.
class LogSpyNetworkCall {
  LogSpyNetworkCall._(this._recorder, this.entry);

  final NetworkRecorder _recorder;

  /// The entry this call updates.
  final LogSpyNetworkEntry entry;

  /// Replaces the request body once it is known (for streamed bodies).
  void requestBody(Object? body) {
    if (entry.isDone) return;
    entry.requestBody = NetworkRecorder.describeBody(
      body,
      contentType: NetworkRecorder._header(entry.requestHeaders, 'content-type'),
      max: _recorder.runtime.config.capture.maxBodyBytes,
    );
  }

  /// The status line and headers arrived.
  void headers({
    required int status,
    String? statusText,
    Iterable<MapEntry<String, String>> headers = const [],
  }) {
    if (entry.isDone) return;
    entry
      ..status = status
      ..statusText = statusText ?? _reason(status)
      ..readyState = 2
      ..responseHeaders = redactHeaders(headers, _recorder.runtime.config.capture.redactHeaders)
      ..contentType = NetworkRecorder._header(headers, 'content-type');
    _recorder.runtime.emitNetwork(entry);
  }

  /// The response finished. [body] is a String, bytes, or a decoded JSON
  /// value.
  ///
  /// Set [oversize] when the body was larger than the limit and not kept.
  void complete({
    Object? body,
    int? status,
    String? statusText,
    Iterable<MapEntry<String, String>>? headers,
    bool oversize = false,
  }) {
    if (entry.isDone) return;
    if (status != null && entry.readyState < 2) {
      this.headers(status: status, statusText: statusText, headers: headers ?? const []);
    }
    final max = _recorder.runtime.config.capture.maxBodyBytes;
    final size = body is List<int>
        ? body.length
        : body is String
            ? body.length
            : 0;
    if (oversize || size > max) {
      entry
        ..responseBody = ''
        ..responseReason = 'Exceed maximum limit';
    } else {
      entry.responseBody = body is List<int>
          ? NetworkRecorder.describeBytes(body, contentType: entry.contentType, max: max)
          : NetworkRecorder.describeBody(body, contentType: entry.contentType, max: max);
    }
    entry
      ..readyState = 4
      ..endTime = DateTime.now();
    _recorder.runtime.emitNetwork(entry);
  }

  /// The request failed before a full response.
  void fail(Object error, {int? status}) {
    if (entry.isDone) return;
    entry
      ..error = safeToString(error)
      ..status = status ?? entry.status
      ..statusText = entry.status == 0 ? 'Failed' : entry.statusText
      ..responseReason = safeToString(error)
      ..readyState = 4
      ..endTime = DateTime.now();
    _recorder.runtime.emitNetwork(entry);
  }

  static String _reason(int status) => switch (status) {
        200 => 'OK',
        201 => 'Created',
        204 => 'No Content',
        301 => 'Moved Permanently',
        302 => 'Found',
        304 => 'Not Modified',
        400 => 'Bad Request',
        401 => 'Unauthorized',
        403 => 'Forbidden',
        404 => 'Not Found',
        409 => 'Conflict',
        422 => 'Unprocessable Entity',
        429 => 'Too Many Requests',
        500 => 'Internal Server Error',
        502 => 'Bad Gateway',
        503 => 'Service Unavailable',
        504 => 'Gateway Timeout',
        _ => '',
      };
}
