import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:meta/meta.dart';

import '../../core/ids.dart';
import '../../core/runtime.dart';
import '../../format/redact_body.dart';
import '../../format/text.dart';
import '../../model/entries.dart';
import '../../model/form_field.dart';
import '../../protocol/atoms.dart';
import 'body_limit.dart';
import 'form_body.dart';

/// A body as it is recorded: its [text], how it was [cut], and whether the
/// text is a note because the body was [over] the limit.
typedef _Body = ({String? text, LogSpyCut? cut, bool over});

/// Turns raw request and response data into panel updates. Shared by the
/// `dart:io` capture, the `package:http` wrapper and add-ons such as
/// `logspy_dio`.
class NetworkRecorder {
  /// Creates a recorder for [runtime].
  NetworkRecorder(this.runtime);

  /// The owning runtime.
  final LogSpyRuntime runtime;

  static const Duration _claimTtl = Duration(seconds: 60);
  static const int _maxClaims = 200;
  static final Object _zoneClaim = Object();

  final Map<String, List<DateTime>> _claims = {};

  /// The clock claims expire by and WebSocket messages are timed by. Tests
  /// replace it.
  DateTime Function() now = DateTime.now;

  /// Claims not yet taken or purged.
  @visibleForTesting
  int get claimCount => _claims.values.fold(0, (n, list) => n + list.length);

  /// Whether requests to [url] should be recorded at all.
  bool wants(Uri url) {
    final capture = runtime.config.capture;
    if (!capture.network || !runtime.accepting) return false;
    if (runtime.endpoints.owns(url)) return false;
    final text = url.toString();
    return !capture.ignoreUrls.any(text.contains);
  }

  /// A higher-level client (Dio) is about to send this request through
  /// `dart:io`; the `dart:io` capture should skip it. A claim nobody takes
  /// expires.
  void claim(String method, Uri url) {
    final time = now();
    _purge(time);
    (_claims[_key(method, url)] ??= []).add(time);
    for (var extra = claimCount - _maxClaims; extra > 0; extra--) {
      final key = _claims.keys.first;
      final list = _claims[key]!..removeAt(0);
      if (list.isEmpty) _claims.remove(key);
    }
  }

  /// Runs [send], during which the first `dart:io` request for [method] and
  /// [url] counts as claimed. For a client that may not use `dart:io` at all:
  /// nothing is left behind when it does not.
  T claimDuring<T>(String method, Uri url, T Function() send) => runZoned(
        send,
        zoneValues: {
          _zoneClaim: <String>[_key(method, url)],
        },
      );

  /// Whether a higher-level client already records this request. Consumes
  /// the claim.
  bool takeClaim(String method, Uri url) {
    final key = _key(method, url);
    final sending = Zone.current[_zoneClaim];
    if (sending is List<String> && sending.remove(key)) return true;
    _purge(now());
    final list = _claims[key];
    if (list == null) return false;
    list.removeAt(0);
    if (list.isEmpty) _claims.remove(key);
    return true;
  }

  void _purge(DateTime time) {
    final cutoff = time.subtract(_claimTtl);
    _claims.removeWhere((_, list) {
      list.removeWhere((t) => t.isBefore(cutoff));
      return list.isEmpty;
    });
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
    final rules = runtime.scrubber;
    final limit = LogSpyBodyLimit(runtime.capture, url.toString());
    final safeUrl = rules.url(url);
    if (body is LogSpyFormBody) {
      // Clients set this header, with the boundary, after LOGSPY has looked.
      headers = [
        for (final h in headers)
          if (h.key.toLowerCase() != 'content-type') h,
        const MapEntry('content-type', 'multipart/form-data'),
      ];
    }
    final entry = LogSpyNetworkEntry(
      id: randomId(),
      method: method.toUpperCase(),
      url: safeUrl,
      startTime: DateTime.now(),
      source: source,
      requestHeaders: rules.headers(headers),
    );
    _setRequestBody(entry, body, limit);
    runtime.emitNetwork(entry);
    return LogSpyNetworkCall._(this, entry, limit);
  }

  void _setRequestBody(
    LogSpyNetworkEntry entry,
    Object? body,
    LogSpyBodyLimit limit,
  ) {
    final contentType = _header(entry.requestHeaders, 'content-type');
    int? total;
    List<LogSpyFormField>? form;
    String? lines;
    if (body is LogSpyFormBody) {
      final fields = _formFields(body, entry.url, limit);
      form = fields.fields;
      lines = form.join('\n');
      total = fields.total;
    }
    final read = _readBody(
      lines ?? body,
      url: entry.url,
      contentType: contentType,
      limit: limit,
      total: total,
    );
    final text = read.text;
    if (read.cut != null || read.over) form = null;
    // What was hidden in the text, for example by the app's redactor, must not
    // come back with the fields.
    if (form != null && text != lines) form = LogSpyFormField.parse(text ?? '');
    entry
      ..requestBody = text
      ..requestTruncated = read.cut
      ..requestForm = form == null || form.isEmpty ? null : form;
  }

  // Hides the secret fields here and not in the joined text, where a value
  // with line breaks in it looks like more fields. `total` is the size the
  // lines would have had, when a value was too long to take whole.
  ({List<LogSpyFormField> fields, int? total}) _formFields(
    LogSpyFormBody form,
    Uri url,
    LogSpyBodyLimit limit,
  ) {
    final rules = runtime.scrubber;
    var left = 0;
    String value(String raw) {
      final size = utf8Length(raw);
      if (size <= limit.max) return raw;
      final head = dropLastRun(utf8Prefix(raw, limit.max));
      left += size - utf8Length(head);
      return head;
    }

    final fields = [
      for (final f in form.fields)
        LogSpyFormField(
          wellFormed(f.key),
          rules.isSecretName(f.key)
              ? redacted
              : wellFormed(
                  redactBody(
                        value(f.value),
                        url: url,
                        keys: rules.capture.redactBodyKeys,
                        patterns: rules.patterns,
                      ) ??
                      '',
                ),
        ),
      for (final f in form.files)
        LogSpyFormField.file(wellFormed(f.field), wellFormed(f.filename ?? ''), f.length),
    ];
    return (
      fields: fields,
      total: left == 0 ? null : utf8Length(fields.join('\n')) + left,
    );
  }

  String? _safeBody(String? text, Uri url, String? contentType) {
    final safe = runtime.scrubber.body(
      text,
      url: url,
      contentType: contentType,
    );
    return safe == null ? null : wellFormed(safe);
  }

  // Cuts [body] to the [limit] and hides its secrets, in this order: at most
  // the limit is taken, secrets are hidden, then it is cut to the preview.
  // [total] is the size of the whole, when [body] is only its start, and
  // [incomplete] says that the rest never arrived.
  _Body _readBody(Object? body,
      {required Uri url,
      required LogSpyBodyLimit limit,
      String? contentType,
      int? total,
      bool incomplete = false}) {
    if (body == null) return (text: null, cut: null, over: false);
    final type = (contentType ?? '').toLowerCase();
    final max = limit.max;
    var kind = 'text';
    var over = false;
    int? size = total;
    String text;

    _Body note(String value) => (text: value, cut: null, over: true);

    if (body is List<int> || body is LogSpyPartialBody) {
      final List<int> bytes;
      if (body is LogSpyPartialBody) {
        bytes = body.head;
        size = body.total;
        over = true;
      } else {
        bytes = body as List<int>;
        size = bytes.length;
        over = bytes.length > max;
      }
      final sizeNote = _size(size ?? bytes.length);
      if (type.startsWith('image/')) {
        if (over || bytes.length > math.min(max, 512 * 1024)) return note('(image, $sizeNote)');
        return (
          text: describeBytes(bytes, contentType: contentType, max: max),
          cut: null,
          over: false
        );
      }
      final textual = type.isEmpty ||
          type.contains('json') ||
          type.contains('text') ||
          type.contains('xml') ||
          type.contains('javascript') ||
          type.contains('urlencoded');
      if (!textual) {
        return (text: '(binary, $sizeNote)', cut: null, over: over);
      }
      if (over || incomplete) {
        final head = wholeUtf8(bytes.length > max ? bytes.sublist(0, max) : bytes);
        try {
          text = utf8.decode(head);
        } catch (_) {
          if (type.isEmpty) return (text: '(binary, $sizeNote)', cut: null, over: over);
          text = utf8.decode(head, allowMalformed: true);
        }
      } else {
        text = describeBytes(bytes, contentType: contentType, max: max);
      }
    } else if (body is Map || body is List) {
      try {
        // Closed by encodeJson.
        // ignore: close_sinks
        final json = encodeJson(body, max);
        over = json.isCut;
        size = json.total;
        kind = 'json';
        text = utf8.decode(over ? wholeUtf8(json.bytes) : json.bytes, allowMalformed: true);
      } catch (_) {
        text = utf8Prefix(safeToString(body), max);
      }
    } else {
      final whole = body is String
          ? body
          : body is Stream
              ? '(stream)'
              : safeToString(body);
      final length = utf8Length(whole);
      over = length > max || (size != null && size > length);
      size ??= length;
      if (over && whole.startsWith('data:')) return note('(binary, ${_size(size)})');
      text = over ? utf8Prefix(whole, max) : whole;
    }

    _Body nothingKept() => note(size == null
        ? '(body over the ${max ~/ 1024} KB limit)'
        : '($kind, ${_size(size)}, over the limit)');
    if (over && limit.preview == 0) return nothingKept();
    if (over || incomplete) text = dropLastRun(text);
    final safe = _safeBody(text, url, contentType) ?? '';
    if (!over) return (text: safe, cut: null, over: false);
    final kept = utf8Prefix(safe, limit.preview);
    // Not one whole word of it fits, for example a long run of base64.
    if (kept.isEmpty) return nothingKept();
    return (text: kept, cut: LogSpyCut(utf8Length(kept), size), over: true);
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
        // Kept as JSON so its secret fields can still be found.
        final json = jsonEncode(body, toEncodable: (v) => '$v');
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
    final size = _size(bytes.length);
    if (type.startsWith('image/')) {
      if (bytes.length > math.min(max, 512 * 1024)) return '(image, $size)';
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
      if (bytes.length > max) return '(text, $size, over the limit)';
      try {
        return utf8.decode(bytes);
      } catch (_) {
        if (type.isNotEmpty) return utf8.decode(bytes, allowMalformed: true);
      }
    }
    return '(binary, $size)';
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
  LogSpyNetworkCall._(this._recorder, this.entry, this._limit);

  final NetworkRecorder _recorder;
  final LogSpyBodyLimit _limit;

  /// The most of a body that may be buffered for this request.
  @internal
  int get maxBody => _limit.max;

  /// The entry this call updates. Part of LOGSPY's internal model, so add-ons
  /// must not read it.
  @internal
  final LogSpyNetworkEntry entry;

  /// Replaces the request body once it is known (for streamed bodies).
  void requestBody(Object? body) {
    if (entry.isDone || entry.dropped || !_recorder.runtime.accepting) return;
    _recorder._setRequestBody(entry, body, _limit);
  }

  /// What the app sends, for a call that was started before that was known.
  @internal
  void sent({Iterable<MapEntry<String, String>> headers = const [], Object? body}) {
    final runtime = _recorder.runtime;
    if (entry.isDone || entry.dropped || !runtime.accepting) return;
    entry.requestHeaders
      ..clear()
      ..addAll(runtime.scrubber.headers(headers));
    _recorder._setRequestBody(entry, body, _limit);
    runtime.emitNetwork(entry);
  }

  /// The status line and headers arrived.
  void headers({
    required int status,
    String? statusText,
    Iterable<MapEntry<String, String>> headers = const [],
  }) {
    if (entry.isDone) return;
    final rules = _recorder.runtime.scrubber;
    entry
      ..status = status
      ..statusText = rules.patterns(statusText ?? _reason(status))
      ..readyState = 2
      // While not capturing the status is kept, the headers are not.
      ..responseHeaders =
          !_recorder.runtime.accepting || entry.dropped ? const [] : rules.headers(headers)
      ..contentType = switch (NetworkRecorder._header(
        headers,
        'content-type',
      )) {
        final type? => rules.patterns(type),
        null => null,
      };
    _recorder.runtime.emitNetwork(entry);
  }

  /// The response finished. [body] is a String, bytes, or a decoded JSON
  /// value.
  ///
  /// Set [oversize] when the body was larger than the limit and not kept.
  /// [reason] says why the body is missing or only the part that was read.
  void complete({
    Object? body,
    int? status,
    String? statusText,
    Iterable<MapEntry<String, String>>? headers,
    bool oversize = false,
    String? reason,
  }) {
    if (entry.isDone) return;
    if (status != null && entry.readyState < 2) {
      this.headers(status: status, statusText: statusText, headers: headers ?? const []);
    }
    final why = reason == null ? null : _recorder.runtime.scrubber.patterns(reason);
    if (_recorder.runtime.paused) {
      entry.responseReason = 'LOGSPY was paused';
    } else if (!_recorder.runtime.accepting || entry.dropped) {
      entry.responseReason = 'Tracking was off';
    } else if (oversize) {
      entry
        ..responseBody = ''
        ..responseReason = why ?? 'Exceed maximum limit';
    } else if (why != null && entry.kind == LogSpyNetworkKind.image) {
      // A part of an image cannot be shown.
      entry
        ..responseBody = ''
        ..responseReason = why;
    } else {
      final read = _recorder._readBody(
        body,
        url: entry.url,
        contentType: entry.contentType,
        limit: _limit,
        incomplete: why != null,
      );
      // A note about a body over the limit is the reason, not the body.
      final dropped = read.over && read.cut == null;
      entry
        ..responseBody = dropped ? '' : read.text
        ..responseTruncated = read.cut
        ..responseReason = read.cut?.label ?? (dropped ? why ?? 'Exceed maximum limit' : why);
    }
    entry
      ..readyState = 4
      ..endTime = DateTime.now();
    _recorder.runtime.emitNetwork(entry, finishing: true);
  }

  /// The request failed before a full response.
  void fail(Object error, {int? status}) {
    if (entry.isDone) return;
    final text = wellFormed(_recorder.runtime.scrubber.text(safeToString(error)));
    entry
      ..error = text
      ..status = status ?? entry.status
      ..statusText = entry.status == 0 ? 'Failed' : entry.statusText
      ..responseReason = text
      ..readyState = 4
      ..endTime = DateTime.now();
    _recorder.runtime.emitNetwork(entry, finishing: true);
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
