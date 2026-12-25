// GENERATED CODE. DO NOT EDIT BY HAND.
// Copied by tool/gen_settings.dart from packages/logspy/lib/src/rules/scrubber.dart.
// Formatted here at 80 columns.
// ignore_for_file: curly_braces_in_flow_control_structures

import 'capture.dart';
import 'patterns.dart';
import 'redact.dart';
import 'redact_body.dart';

/// Every rule of one capture config, ready to apply to the copy of a value:
/// first the secret names, then the text patterns, then the app's own
/// redactor. When a step throws, the whole value becomes `<redacted>`.
class LogSpyScrubber {
  /// The rules of [capture].
  LogSpyScrubber(this.capture)
    : _names = {
        ...capture.redactBodyKeys,
        ...capture.redactQueryParams,
        ...capture.redactHeaders,
      },
      _keys = SecretNames(capture.redactBodyKeys),
      _headers = {for (final h in capture.redactHeaders) h.toLowerCase()};

  /// The config these rules come from.
  final LogSpyCapture capture;

  final Set<String> _names;
  final SecretNames _keys;
  final Set<String> _headers;

  /// Whether the app's console redactor is running now. What it prints or logs
  /// is not captured, or it would never end.
  static bool busy = false;

  /// Whether the value of [name] in a map or an object is secret.
  bool isSecretName(String name) => _keys.contains(name);

  /// [value] with what the text patterns find replaced.
  String patterns(String value) {
    try {
      return applyPatterns(value, capture.redactPatterns, _names);
    } catch (_) {
      return redacted;
    }
  }

  /// The parts of one log call, with what a secret name before them hides.
  List<Object?> parts(List<Object?> values) {
    try {
      return hideSplitParts(values, capture.redactPatterns, _names);
    } catch (_) {
      return const [redacted];
    }
  }

  /// A text that is not a body: an error, a route, a note.
  String text(String value) {
    try {
      var out = redactUrlsInText(value, capture.redactQueryParams);
      if (out.startsWith('{') || out.startsWith('[')) {
        out = redactBody(out, url: Uri(), keys: capture.redactBodyKeys) ?? out;
      }
      return applyPatterns(out, capture.redactPatterns, _names);
    } catch (_) {
      return redacted;
    }
  }

  /// A console text: [text], then the app's `consoleRedactor`.
  String console(String value) {
    final out = text(value);
    final redactor = capture.consoleRedactor;
    if (redactor == null) return out;
    final outer = busy;
    busy = true;
    try {
      return redactor(out) ?? out;
    } catch (_) {
      return redacted;
    } finally {
      busy = outer;
    }
  }

  /// A request or response body, or a WebSocket message.
  String? body(String? value, {required Uri url, String? contentType}) =>
      redactBody(
        value,
        url: url,
        keys: capture.redactBodyKeys,
        patterns: patterns,
        redactor: capture.redactor,
        contentType: contentType,
      );

  /// [value] with secret parameters, the password and what the patterns find
  /// replaced.
  Uri url(Uri value) {
    try {
      var out = redactUrl(value, capture.redactQueryParams);
      if (capture.redactPatterns.isEmpty) return out;
      if (out.hasQuery) {
        // As the server reads them: `q=password%3Dabc` is a secret too.
        final query = [
          for (final pair in out.query.split('&')) _queryPair(pair),
        ].join('&');
        if (query != out.query) out = out.replace(query: query);
      }
      final text = out.toString();
      final safe = patterns(text);
      if (safe == text) return out;
      return Uri.tryParse(safe) ??
          Uri(scheme: value.scheme, host: value.host, path: '/$redacted');
    } catch (_) {
      return Uri(scheme: value.scheme, host: value.host, path: '/$redacted');
    }
  }

  String _queryPair(String pair) {
    final equals = pair.indexOf('=');
    final from = equals + 1;
    if (from >= pair.length) return pair;
    final String decoded;
    try {
      decoded = Uri.decodeQueryComponent(pair.substring(from));
    } catch (_) {
      return pair;
    }
    if (decoded == redacted || patterns(decoded) == decoded) return pair;
    return '${pair.substring(0, from)}$redacted';
  }

  /// Header values with secret headers and what the patterns find replaced. A
  /// header named like a secret body field, such as `token`, is secret too.
  List<MapEntry<String, String>> headers(
    Iterable<MapEntry<String, String>> values,
  ) => [
    for (final h in redactHeaders(
      values,
      capture.redactHeaders,
      queryParams: capture.redactQueryParams,
    ))
      MapEntry(
        h.key,
        h.value == redacted || h.value.isNotEmpty && isSecretName(h.key)
            ? redacted
            : patterns(h.value),
      ),
  ];

  /// A copy of the maps, lists and sets in [value] with the values of secret
  /// names replaced, for the text of a console line.
  Object? plain(Object? value, [Set<Object>? seen]) {
    if (value is! Map && value is! List && value is! Set) return value;
    final open = seen ?? Set<Object>.identity();
    if (open.length > 50 || !open.add(value!)) return '…';
    try {
      if (value is Map) {
        return <Object?, Object?>{
          for (final e in value.entries)
            e.key:
                e.value != null && isSecretName('${e.key}')
                    ? redacted
                    : plain(e.value, open),
        };
      }
      final items = (value as Iterable<Object?>).map(
        (item) => plain(item, open),
      );
      return value is Set ? items.toSet() : items.toList();
    } catch (_) {
      return redacted;
    } finally {
      open.remove(value);
    }
  }

  /// A message that is already in LOGSPY's own wire form, scrubbed again. For
  /// what was kept before these rules arrived.
  Object? wire(Object? value, [String? key]) {
    if (value is String) {
      return const {'id', '__atomId', 'type'}.contains(key)
          ? value
          : text(value);
    }
    if (value is Map) {
      return <String, Object?>{
        for (final e in value.entries) '${e.key}': wire(e.value, '${e.key}'),
      };
    }
    if (value is! List) return value;
    // `[name, value]` pairs.
    final isHeaders = key == 'requestHeader' || key == 'responseHeader';
    if (isHeaders || key == 'requestPayload') {
      return [
        for (final item in value)
          if (item is List && item.length == 2)
            [
              item[0],
              isSecretName('${item[0]}') ||
                      isHeaders && _headers.contains('${item[0]}'.toLowerCase())
                  ? redacted
                  : wire(item[1]),
            ]
          else
            wire(item),
      ];
    }
    return [for (final item in value) wire(item)];
  }
}
