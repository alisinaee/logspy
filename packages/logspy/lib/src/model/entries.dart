import 'package:flutter/foundation.dart';

import '../capture/network/body_limit.dart';
import '../core/config.dart';
import 'form_field.dart';

/// Where a console entry came from.
enum LogSpySource {
  /// `print`.
  print,

  /// `debugPrint`.
  debugPrint,

  /// `LogSpy.log`.
  api,

  /// `FlutterError.onError`.
  flutterError,

  /// `PlatformDispatcher.onError` or an uncaught zone error.
  uncaughtError,

  /// The Talker add-on.
  talker,

  /// Another add-on or integration.
  integration,
}

/// One console line, as kept on the device.
@immutable
class LogSpyLogEntry {
  /// Creates an entry.
  const LogSpyLogEntry({
    required this.id,
    required this.time,
    required this.level,
    required this.text,
    required this.source,
    this.tag,
    this.stackTrace,
    this.sourceName,
  });

  /// Unique id, shared with the panel message.
  final String id;

  /// When it was logged.
  final DateTime time;

  /// Severity.
  final LogSpyLevel level;

  /// Plain text, ANSI codes removed.
  final String text;

  /// Where it came from.
  final LogSpySource source;

  /// Specific add-on name when logged through an integration (e.g. `logger`,
  /// `logging`, `bloc`, `riverpod`, `talker`), or null.
  final String? sourceName;

  /// Optional tag, for example a Talker key or logger name.
  final String? tag;

  /// Stack trace for errors.
  final String? stackTrace;

  /// Whether this is an error the Errors tab should list.
  bool get isError =>
      level == LogSpyLevel.error ||
      source == LogSpySource.flutterError ||
      source == LogSpySource.uncaughtError;
}

/// What kind of resource a request fetched. Used by filters.
enum LogSpyNetworkKind {
  /// JSON, text, XML, form data: API calls.
  api,

  /// Images.
  image,

  /// Audio, video and fonts.
  media,

  /// Everything else.
  other,
}

/// One network request. Mutable while the request runs; [revision] changes
/// on every update.
class LogSpyNetworkEntry {
  /// Creates a request entry in the "opened" state.
  LogSpyNetworkEntry({
    required this.id,
    required this.method,
    required this.url,
    required this.startTime,
    required this.source,
    List<MapEntry<String, String>>? requestHeaders,
    this.requestBody,
  }) : requestHeaders = requestHeaders ?? [];

  /// Unique id, shared with the panel.
  final String id;

  /// HTTP method, upper case.
  final String method;

  /// Full URL.
  final Uri url;

  /// When the request started.
  final DateTime startTime;

  /// `io`, `http`, `dio` or an add-on name.
  final String source;

  /// Request headers after redaction.
  final List<MapEntry<String, String>> requestHeaders;

  /// Request body as text, or a description for binary bodies.
  String? requestBody;

  /// Set when [requestBody] is only the start of the body.
  LogSpyCut? requestTruncated;

  /// Set when [responseBody] is only the start of the body.
  LogSpyCut? responseTruncated;

  /// The fields of a multipart form. [requestBody] has them as lines.
  List<LogSpyFormField>? requestForm;

  /// 0 until headers arrive, and for failed requests.
  int status = 0;

  /// `Pending`, the reason phrase, or the error.
  String statusText = 'Pending';

  /// 1 opened, 2 headers received, 4 done (XHR states, as the panel expects).
  int readyState = 1;

  /// Response headers after redaction.
  List<MapEntry<String, String>> responseHeaders = [];

  /// Response body as text, a data URL for small images, or a description.
  String? responseBody;

  /// Why the body is missing, for example `Exceed maximum limit`.
  String? responseReason;

  /// Response content type, from the headers.
  String? contentType;

  /// When the response finished.
  DateTime? endTime;

  /// The error, when the request failed.
  String? error;

  /// Bumped on every change.
  int revision = 0;

  /// Characters of bodies held, for the viewer's memory budget.
  int get bodySize => (requestBody?.length ?? 0) + (responseBody?.length ?? 0);

  /// Set when the request started before LOGSPY knew whether to track and the
  /// answer was no: it is never stored or sent.
  bool dropped = false;

  /// Resource kind, from the response content type.
  LogSpyNetworkKind get kind {
    final type = (contentType ?? '').toLowerCase();
    if (type.startsWith('image/')) return LogSpyNetworkKind.image;
    if (type.startsWith('audio/') || type.startsWith('video/') || type.contains('font')) {
      return LogSpyNetworkKind.media;
    }
    if (type.isEmpty ||
        type.contains('json') ||
        type.contains('text') ||
        type.contains('xml') ||
        type.contains('form')) {
      return LogSpyNetworkKind.api;
    }
    return LogSpyNetworkKind.other;
  }

  /// Whether the request has finished, well or badly.
  bool get isDone => readyState == 4;

  /// Whether the request is still under way.
  bool get isPending => !isDone;

  /// Whether the request failed or returned an error status.
  bool get isFailed => isDone && (error != null || status == 0 || status >= 400);

  /// Whether the server had answered with a good status when the request
  /// failed, for example because the connection was lost.
  bool get brokeOff => error != null && status > 0 && status < 400;

  /// The status as a line of text, such as `200 OK` or `Failed after 200 OK`.
  String get statusLine {
    if (!isDone && status == 0) return statusText;
    final answer = status == 0 ? '' : '$status $statusText'.trimRight();
    if (answer.isEmpty) return 'Failed';
    return brokeOff ? 'Failed after $answer' : answer;
  }

  /// Time taken, once done.
  Duration? get duration => endTime?.difference(startTime);

  /// The panel's `RequestItem`.
  Map<String, Object?> toWire() {
    final start = startTime.millisecondsSinceEpoch;
    final end = endTime?.millisecondsSinceEpoch ?? 0;
    return {
      'id': id,
      'method': method,
      'url': url.toString(),
      'requestType': 'fetch',
      'requestHeader': [
        for (final h in requestHeaders) [h.key, h.value],
      ],
      'requestPayload': requestForm?.map((f) => f.toWire()).toList() ?? requestBody,
      'postData': requestBody,
      'withCredentials': false,
      // The panel, the command line and AI tools know a failed request by its
      // status alone.
      'status': brokeOff ? 0 : status,
      'statusText': brokeOff ? 'Failed' : statusText,
      'readyState': readyState,
      'response': responseBody ?? '',
      if (requestTruncated case final cut?) 'requestTruncated': cut.toWire(),
      if (responseTruncated case final cut?) 'responseTruncated': cut.toWire(),
      'responseReason': brokeOff
          ? '$responseReason (after ${'$status $statusText'.trimRight()})'
          : responseReason,
      'responseType': kind == LogSpyNetworkKind.image ? 'blob' : 'text',
      'responseHeader': responseHeaders.isEmpty
          ? null
          : [
              for (final h in responseHeaders) [h.key, h.value],
            ],
      'startTime': start,
      'endTime': end,
      'costTime': end == 0 ? 0 : end - start,
      'lastEventId': '',
    };
  }
}

/// One navigation step.
@immutable
class LogSpyRouteEntry {
  /// Creates a route entry.
  const LogSpyRouteEntry({
    required this.time,
    required this.operation,
    required this.kind,
    required this.name,
    this.isNamed = true,
    this.address = '',
  });

  /// When it happened.
  final DateTime time;

  /// `push`, `pop`, `replace`, `remove`, `open` or `close`.
  final String operation;

  /// `page`, `dialog` or `sheet`.
  final String kind;

  /// Route name or a description of the route.
  final String name;

  /// Whether [name] says more than the [kind], such as `Unnamed page`.
  final bool isNamed;

  /// URL or path, when the router knows it.
  final String address;

  /// The console marker the panel's Routing tab reads.
  String toMarker() => [
        '[ROUTE]',
        operation,
        kind,
        name,
        address,
        '',
        '${time.millisecondsSinceEpoch}',
      ].join('\x1f');
}
