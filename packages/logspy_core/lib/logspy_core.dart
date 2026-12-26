/// Pure-Dart core client and secret scrubber for LOGSPY Wire Protocol v1.
///
/// Designed for Dart servers (`shelf`, `dart_frog`, `serverpod`), CLI tools,
/// and isolates without requiring the Flutter SDK.
library;

import 'package:meta/meta.dart';

/// Log severity matching LOGSPY Wire Protocol v1.
enum LogSpyCoreLevel {
  /// Fine-grained debug detail.
  debug,

  /// Standard log output.
  log,

  /// Informational event.
  info,

  /// Warning.
  warn,

  /// Error or failure.
  error,
}

/// Configuration for [LogSpyCoreClient].
@immutable
class LogSpyCoreConfig {
  /// Creates a configuration.
  const LogSpyCoreConfig({
    required this.enabled,
    required this.server,
    this.project = 'default',
    this.ingestKey,
    this.redactHeaders = LogSpyCoreScrubber.defaultHeaders,
    this.redactKeys = LogSpyCoreScrubber.defaultKeys,
  });

  /// Master switch. When false, nothing is recorded.
  final bool enabled;

  /// LOGSPY server `host[:port]`.
  final String server;

  /// Project grouping label.
  final String project;

  /// Optional `X-LogSpy-Key` for authenticated settings/report endpoints.
  final String? ingestKey;

  /// Header names to redact (case-insensitive).
  final Set<String> redactHeaders;

  /// Body/query key names to redact (case- and separator-insensitive).
  final Set<String> redactKeys;
}

/// Pure-Dart secret scrubber covering headers, URLs, JSON maps, and text.
class LogSpyCoreScrubber {
  /// Creates a scrubber with [redactHeaders] and [redactKeys].
  const LogSpyCoreScrubber({
    this.redactHeaders = defaultHeaders,
    this.redactKeys = defaultKeys,
  });

  /// Replacement marker for redacted secrets.
  static const String redacted = '<redacted>';

  /// Default secret header names.
  static const Set<String> defaultHeaders = {
    'authorization',
    'proxy-authorization',
    'cookie',
    'set-cookie',
    'x-api-key',
    'x-auth-token',
    'x-access-token',
    'x-csrf-token',
    'x-xsrf-token',
    'x-session-token',
    'x-session-id',
    'x-logspy-key',
  };

  /// Default secret key names.
  static const Set<String> defaultKeys = {
    'password',
    'passwd',
    'pwd',
    'secret',
    'client_secret',
    'private_key',
    'authorization',
    'cookie',
    'jwt',
    'access_token',
    'refresh_token',
    'id_token',
    'auth_token',
    'session_id',
    'token',
    'api_key',
    'apikey',
    'otp',
    'pin',
    'cvv',
  };

  static final RegExp _jwt =
      RegExp(r'\beyJ[A-Za-z0-9_-]+\.eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\b');
  static final RegExp _bearer =
      RegExp(r'\b(Bearer|Basic)\s+[A-Za-z0-9._~+/=-]+', caseSensitive: false);

  /// Configured header names.
  final Set<String> redactHeaders;

  /// Configured key names.
  final Set<String> redactKeys;

  static String _norm(String key) =>
      key.toLowerCase().replaceAll(RegExp(r'[_-]'), '');

  /// Redacts sensitive HTTP header values.
  Map<String, String> headers(Map<String, String> input) {
    final blocked = redactHeaders.map((h) => h.toLowerCase()).toSet();
    return {
      for (final e in input.entries)
        e.key: blocked.contains(e.key.toLowerCase()) ? redacted : text(e.value),
    };
  }

  /// Redacts secret patterns (JWT, Bearer/Basic) in free-form text.
  String text(String input) => input
      .replaceAll(_jwt, redacted)
      .replaceAllMapped(_bearer, (m) => '${m.group(1)} $redacted');

  /// Recursively redacts secret keys in decoded JSON values.
  Object? json(Object? value) {
    final blocked = redactKeys.map(_norm).toSet();
    Object? walk(Object? v) {
      if (v is Map) {
        return {
          for (final e in v.entries)
            '${e.key}':
                blocked.contains(_norm('${e.key}')) ? redacted : walk(e.value),
        };
      }
      if (v is List) return [for (final item in v) walk(item)];
      if (v is String) return text(v);
      return v;
    }

    return walk(value);
  }
}

/// Pure-Dart Wire Protocol v1 envelope builder & ring buffer.
class LogSpyCoreClient {
  /// Creates a client for [config].
  LogSpyCoreClient(this.config, {this.maxEntries = 1000})
      : scrubber = LogSpyCoreScrubber(
          redactHeaders: config.redactHeaders,
          redactKeys: config.redactKeys,
        );

  /// Client configuration.
  final LogSpyCoreConfig config;

  /// Active scrubber.
  final LogSpyCoreScrubber scrubber;

  /// Maximum entries retained in memory.
  final int maxEntries;

  final List<Map<String, Object?>> _messages = [];

  /// Buffered Wire Protocol v1 envelopes.
  List<Map<String, Object?>> get messages => List.unmodifiable(_messages);

  /// Records a console message envelope.
  void log(
    String message, {
    LogSpyCoreLevel level = LogSpyCoreLevel.log,
    String? tag,
    String url = '',
    DateTime? time,
  }) {
    if (!config.enabled) return;
    final at = (time ?? DateTime.now()).millisecondsSinceEpoch;
    final envelope = <String, Object?>{
      'type': 'message',
      'data': {
        'role': 'client',
        'type': 'console',
        'data': {
          'logType': level.name,
          'logs': [
            if (tag != null && tag.isNotEmpty) '[$tag]',
            scrubber.text(message),
          ],
          'time': at,
          'url': url,
        },
      },
    };
    _messages.add(envelope);
    while (_messages.length > maxEntries) {
      _messages.removeAt(0);
    }
  }
}
