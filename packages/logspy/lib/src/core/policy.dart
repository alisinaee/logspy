/// The privacy rules of the server. They only add to the app's own: strictest
/// wins, and nothing can remove a name or raise a limit.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'config.dart';

/// What `GET /api/v1/privacy-policy` answered.
@immutable
class LogSpyPolicy {
  const LogSpyPolicy._({
    this.version = 0,
    this.headers = const {},
    this.keys = const {},
    this.patterns = const {},
    this.maxBodyBytes,
  });

  /// No rules: there is no policy, or the server has none to give.
  static const LogSpyPolicy none = LogSpyPolicy._();

  /// Longest answer that is read.
  static const int maxAnswer = 64 * 1024;

  /// How long an answer may take.
  static const Duration timeout = Duration(seconds: 5);

  static const int _maxNames = 100;
  static const int _maxBody = 2 * 1024 * 1024;
  static final RegExp _name = RegExp(r'^[A-Za-z0-9_.-]{1,64}$');
  static final RegExp _separators = RegExp('[_-]');

  /// How often the server's policy was saved; 0 when never.
  final int version;

  /// More headers to hide.
  final Set<String> headers;

  /// More body fields and URL parameters to hide.
  final Set<String> keys;

  /// More patterns to look for.
  final Set<LogSpyPattern> patterns;

  /// A lower body limit.
  final int? maxBodyBytes;

  /// The policy in an answer of the server, or null when it is none. Entries
  /// that are not valid are left out.
  static LogSpyPolicy? parse(Object? answer) {
    if (answer is! Map || answer['success'] != true) return null;
    final data = answer['data'];
    if (data is! Map) return null;
    final version = data['version'];
    if (version is! int || version < 0) return null;
    Set<String> names(Object? list) => {
          if (list is List)
            for (final item in list.take(_maxNames))
              if (item is String &&
                  _name.hasMatch(item) &&
                  item.replaceAll(_separators, '').isNotEmpty)
                item,
        };
    final ids = data['patterns'];
    final max = data['maxBodyBytes'];
    return LogSpyPolicy._(
      version: version,
      headers: names(data['headers']),
      keys: names(data['keys']),
      patterns: {
        if (ids is List)
          for (final pattern in LogSpyPattern.values)
            if (ids.contains(pattern.id)) pattern,
      },
      maxBodyBytes: max is int && max >= 0 && max <= _maxBody ? max : null,
    );
  }

  /// [own] with these rules added.
  LogSpyCapture applyTo(LogSpyCapture own) {
    final limit = maxBodyBytes;
    int lower(int value) => limit == null ? value : math.min(value, limit);
    return LogSpyCapture(
      print: own.print,
      debugPrint: own.debugPrint,
      errors: own.errors,
      network: own.network,
      ioHttpClient: own.ioHttpClient,
      routes: own.routes,
      storage: own.storage,
      redactHeaders: {...own.redactHeaders, ...headers},
      maxBodyBytes: lower(own.maxBodyBytes),
      ignoreUrls: own.ignoreUrls,
      redactBodyKeys: {...own.redactBodyKeys, ...keys},
      redactQueryParams: {...own.redactQueryParams, ...keys},
      redactor: own.redactor,
      redactPatterns: {...own.redactPatterns, ...patterns},
      consoleRedactor: own.consoleRedactor,
      bodyPreviewBytes: own.bodyPreviewBytes,
      urlLimits: {for (final e in own.urlLimits.entries) e.key: lower(e.value)},
    );
  }

  /// Whether these are the same rules as [other].
  bool sameAs(LogSpyPolicy other) =>
      version == other.version &&
      maxBodyBytes == other.maxBodyBytes &&
      setEquals(headers, other.headers) &&
      setEquals(keys, other.keys) &&
      setEquals(patterns, other.patterns);

  /// Whether this hides anything that the app's own rules may not.
  bool get hides => headers.isNotEmpty || keys.isNotEmpty || patterns.isNotEmpty;

  /// Asks the server at [uri]. Null on any failure; never throws.
  static Future<LogSpyPolicy?> fetch(http.Client client, Uri uri) async {
    Future<LogSpyPolicy?> read() async {
      final response = await client.send(http.Request('GET', uri));
      // Listened to and not awaited chunk by chunk: a long answer is dropped
      // as soon as it is too long.
      final body = Completer<List<int>?>();
      final bytes = <int>[];
      late final StreamSubscription<List<int>> subscription;
      subscription = response.stream.listen(
        (chunk) {
          if (body.isCompleted) return;
          if (bytes.length + chunk.length <= maxAnswer) return bytes.addAll(chunk);
          body.complete(null);
          unawaited(subscription.cancel());
        },
        onError: (Object _) {
          if (!body.isCompleted) body.complete(null);
        },
        onDone: () {
          if (!body.isCompleted) body.complete(bytes);
        },
        cancelOnError: true,
      );
      final answer = await body.future;
      if (answer == null || response.statusCode != 200) return null;
      return parse(jsonDecode(utf8.decode(answer)));
    }

    try {
      return await read().timeout(timeout);
    } catch (_) {
      return null;
    }
  }
}
