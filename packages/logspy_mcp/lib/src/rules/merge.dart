// GENERATED CODE. DO NOT EDIT BY HAND.
// Copied by tool/gen_settings.dart from packages/logspy/lib/src/rules/merge.dart.
// Formatted here at 80 columns.
// ignore_for_file: curly_braces_in_flow_control_structures

/// How the server's rules are put together with the app's own.
///
/// What the app's own code limits, the panel cannot open. Everything else the
/// panel decides. Pure Dart, so the server's Lab runs the same rules.
library;

import 'dart:math' as math;

import 'package:meta/meta.dart';

import 'capture.dart';

final RegExp _name = RegExp(r'^[A-Za-z0-9_.-]{1,64}$');
final RegExp _separators = RegExp('[_-]');

const int _maxNames = 100;
const int _maxBody = 2 * 1024 * 1024;
const int _maxUrlLimits = 50;
const int _maxUrlKeyLen = 200;
const int _maxIgnoreUrls = 100;
const int _maxIgnoreUrlLen = 200;

/// The header and field names in [list] that are valid, at most 100 of them.
Set<String> parseSecretNames(Object? list) => Set.unmodifiable({
  if (list is List)
    for (final item in list.take(_maxNames))
      if (item is String &&
          _name.hasMatch(item) &&
          item.replaceAll(_separators, '').isNotEmpty)
        item,
});

bool _sameSet<T>(Set<T> a, Set<T> b) =>
    a.length == b.length && a.containsAll(b);

bool _sameList(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _sameMap(Map<String, int> a, Map<String, int> b) =>
    a.length == b.length && a.entries.every((e) => b[e.key] == e.value);

bool? _asBool(Object? value) => value is bool ? value : null;

int? _asBytes(Object? value) =>
    value is int && value >= 0 && value <= _maxBody ? value : null;

/// Privacy rules of the server.
@immutable
class LogSpyRemotePrivacy {
  /// Creates privacy overrides.
  const LogSpyRemotePrivacy({
    this.headers = const {},
    this.keys = const {},
    this.patterns = const {},
    this.maxBodyBytes,
    this.bodyPreviewBytes,
    this.urlLimits = const {},
  });

  /// The rules in the `privacy` object of the server. Entries that are not
  /// valid are left out.
  factory LogSpyRemotePrivacy.parse(Object? raw) {
    if (raw is! Map) return empty;
    final ids = raw['patterns'];
    final urlLimits = <String, int>{};
    final rawLimits = raw['urlLimits'];
    if (rawLimits is Map) {
      for (final entry in rawLimits.entries) {
        if (urlLimits.length >= _maxUrlLimits) break;
        final key = entry.key;
        final value = _asBytes(entry.value);
        if (key is String &&
            key.trim().isNotEmpty &&
            key.runes.length <= _maxUrlKeyLen &&
            value != null) {
          urlLimits[key] = value;
        }
      }
    }
    return LogSpyRemotePrivacy(
      headers: parseSecretNames(raw['headers']),
      keys: parseSecretNames(raw['keys']),
      patterns: {
        if (ids is List)
          for (final pattern in LogSpyPattern.values)
            if (ids.contains(pattern.id)) pattern,
      },
      maxBodyBytes: _asBytes(raw['maxBodyBytes']),
      bodyPreviewBytes: _asBytes(raw['bodyPreviewBytes']),
      urlLimits: Map.unmodifiable(urlLimits),
    );
  }

  /// No privacy overrides.
  static const LogSpyRemotePrivacy empty = LogSpyRemotePrivacy();

  /// Extra HTTP header names to redact.
  final Set<String> headers;

  /// Extra body fields and query parameters to redact.
  final Set<String> keys;

  /// Extra built-in patterns to enforce.
  final Set<LogSpyPattern> patterns;

  /// Optional lower cap on recorded body bytes.
  final int? maxBodyBytes;

  /// Optional lower cap on over-limit body preview bytes.
  final int? bodyPreviewBytes;

  /// Per-URL body caps.
  final Map<String, int> urlLimits;

  /// Whether any rule hides names or patterns beyond the app's defaults.
  bool get hides =>
      headers.isNotEmpty || keys.isNotEmpty || patterns.isNotEmpty;

  /// Whether no privacy override is set.
  bool get isEmpty =>
      !hides &&
      maxBodyBytes == null &&
      bodyPreviewBytes == null &&
      urlLimits.isEmpty;

  /// Whether this equals [other] field by field.
  bool sameAs(LogSpyRemotePrivacy other) =>
      maxBodyBytes == other.maxBodyBytes &&
      bodyPreviewBytes == other.bodyPreviewBytes &&
      _sameSet(headers, other.headers) &&
      _sameSet(keys, other.keys) &&
      _sameSet(patterns, other.patterns) &&
      _sameMap(urlLimits, other.urlLimits);

  /// These rules with [draft] on top: a draft can only add to them.
  LogSpyRemotePrivacy overlaid(LogSpyRemotePrivacy draft) {
    int? lower(int? a, int? b) =>
        a == null
            ? b
            : b == null
            ? a
            : math.min(a, b);
    return LogSpyRemotePrivacy(
      headers: {...headers, ...draft.headers},
      keys: {...keys, ...draft.keys},
      patterns: {...patterns, ...draft.patterns},
      maxBodyBytes: lower(maxBodyBytes, draft.maxBodyBytes),
      bodyPreviewBytes: lower(bodyPreviewBytes, draft.bodyPreviewBytes),
      urlLimits: {
        ...urlLimits,
        for (final e in draft.urlLimits.entries)
          e.key: lower(urlLimits[e.key], e.value)!,
      },
    );
  }

  /// JSON representation matching the server wire format.
  Map<String, Object?> toJson() => {
    'headers': headers.toList(),
    'keys': keys.toList(),
    'patterns': [for (final p in patterns) p.id],
    'maxBodyBytes': maxBodyBytes,
    'bodyPreviewBytes': bodyPreviewBytes,
    'urlLimits': Map<String, int>.from(urlLimits),
  };
}

/// Capture switches and ignored URLs of the server.
@immutable
class LogSpyRemoteCapture {
  /// Creates capture overrides.
  const LogSpyRemoteCapture({
    this.print,
    this.debugPrint,
    this.errors,
    this.network,
    this.ioHttpClient,
    this.routes,
    this.storage,
    this.ignoreUrls = const [],
  });

  /// The `capture` object of the server. Entries that are not valid are left
  /// out.
  factory LogSpyRemoteCapture.parse(Object? raw) {
    if (raw is! Map) return empty;
    final ignoreUrls = <String>[];
    final rawIgnore = raw['ignoreUrls'];
    if (rawIgnore is List) {
      final seen = <String>{};
      for (final item in rawIgnore) {
        if (ignoreUrls.length >= _maxIgnoreUrls) break;
        if (item is String &&
            item.trim().isNotEmpty &&
            item.runes.length <= _maxIgnoreUrlLen &&
            seen.add(item)) {
          ignoreUrls.add(item);
        }
      }
    }
    return LogSpyRemoteCapture(
      print: _asBool(raw['print']),
      debugPrint: _asBool(raw['debugPrint']),
      errors: _asBool(raw['errors']),
      network: _asBool(raw['network']),
      ioHttpClient: _asBool(raw['ioHttpClient']),
      routes: _asBool(raw['routes']),
      storage: _asBool(raw['storage']),
      ignoreUrls: List.unmodifiable(ignoreUrls),
    );
  }

  /// No capture overrides.
  static const LogSpyRemoteCapture empty = LogSpyRemoteCapture();

  /// `false` turns `print` capture off.
  final bool? print;

  /// `false` turns `debugPrint` capture off.
  final bool? debugPrint;

  /// `false` turns uncaught error capture off.
  final bool? errors;

  /// `false` turns network capture off.
  final bool? network;

  /// `false` turns `dart:io` `HttpClient` hooking off.
  final bool? ioHttpClient;

  /// `false` turns navigation route capture off.
  final bool? routes;

  /// `false` turns storage sharing off.
  final bool? storage;

  /// Extra URL substrings to ignore.
  final List<String> ignoreUrls;

  /// Whether no capture override is set.
  bool get isEmpty =>
      print == null &&
      debugPrint == null &&
      errors == null &&
      network == null &&
      ioHttpClient == null &&
      routes == null &&
      storage == null &&
      ignoreUrls.isEmpty;

  /// Whether this equals [other] field by field.
  bool sameAs(LogSpyRemoteCapture other) =>
      print == other.print &&
      debugPrint == other.debugPrint &&
      errors == other.errors &&
      network == other.network &&
      ioHttpClient == other.ioHttpClient &&
      routes == other.routes &&
      storage == other.storage &&
      _sameList(ignoreUrls, other.ignoreUrls);

  /// These switches with [draft] on top: a draft can turn off and ignore
  /// more, not open what is closed here.
  LogSpyRemoteCapture overlaid(LogSpyRemoteCapture draft) {
    bool? both(bool? a, bool? b) => a == false || b == false ? false : b ?? a;
    return LogSpyRemoteCapture(
      print: both(print, draft.print),
      debugPrint: both(debugPrint, draft.debugPrint),
      errors: both(errors, draft.errors),
      network: both(network, draft.network),
      ioHttpClient: both(ioHttpClient, draft.ioHttpClient),
      routes: both(routes, draft.routes),
      storage: both(storage, draft.storage),
      ignoreUrls: [
        ...{...ignoreUrls, ...draft.ignoreUrls},
      ],
    );
  }

  /// JSON representation matching the server wire format.
  Map<String, Object?> toJson() => {
    'print': print,
    'debugPrint': debugPrint,
    'errors': errors,
    'network': network,
    'ioHttpClient': ioHttpClient,
    'routes': routes,
    'storage': storage,
    'ignoreUrls': List<String>.from(ignoreUrls),
  };
}

/// [own] with the server's [privacy] and [capture] rules.
///
/// The server only restricts: a switch is on when both have it on, secret
/// names, patterns and ignored URLs are joined, and byte limits are the lowest.
/// The app's redactor callbacks are kept.
LogSpyCapture mergeCaptureRules(
  LogSpyCapture own, {
  LogSpyRemotePrivacy privacy = LogSpyRemotePrivacy.empty,
  LogSpyRemoteCapture capture = LogSpyRemoteCapture.empty,
}) {
  if (privacy.isEmpty && capture.isEmpty) return own;
  final cap = privacy.maxBodyBytes;
  int capped(int value) => cap == null ? value : math.min(value, cap);
  final maxBody = capped(own.maxBodyBytes);
  var preview = own.bodyPreviewBytes;
  if (cap != null || privacy.bodyPreviewBytes != null) {
    preview = math.min(preview, privacy.bodyPreviewBytes ?? preview);
    preview = math.max(math.min(preview, maxBody), 0);
  }
  return LogSpyCapture(
    print: own.print && (capture.print ?? true),
    debugPrint: own.debugPrint && (capture.debugPrint ?? true),
    errors: own.errors && (capture.errors ?? true),
    network: own.network && (capture.network ?? true),
    ioHttpClient: own.ioHttpClient && (capture.ioHttpClient ?? true),
    routes: own.routes && (capture.routes ?? true),
    storage: own.storage && (capture.storage ?? true),
    redactHeaders:
        privacy.headers.isEmpty
            ? own.redactHeaders
            : {...own.redactHeaders, ...privacy.headers},
    maxBodyBytes: maxBody,
    ignoreUrls:
        capture.ignoreUrls.isEmpty
            ? own.ignoreUrls
            : [
              ...{...own.ignoreUrls, ...capture.ignoreUrls},
            ],
    redactBodyKeys:
        privacy.keys.isEmpty
            ? own.redactBodyKeys
            : {...own.redactBodyKeys, ...privacy.keys},
    redactQueryParams:
        privacy.keys.isEmpty
            ? own.redactQueryParams
            : {...own.redactQueryParams, ...privacy.keys},
    redactor: own.redactor,
    redactPatterns:
        privacy.patterns.isEmpty
            ? own.redactPatterns
            : {...own.redactPatterns, ...privacy.patterns},
    consoleRedactor: own.consoleRedactor,
    bodyPreviewBytes: preview,
    urlLimits: _mergeUrlLimits(own, privacy, capped, maxBody),
  );
}

// The app's own limits alone keep "the first part that matches counts". With
// limits from the server every match counts and the lowest wins: listed from
// the lowest up, the first match is that one.
Map<String, int> _mergeUrlLimits(
  LogSpyCapture own,
  LogSpyRemotePrivacy privacy,
  int Function(int value) capped,
  int maxBody,
) {
  if (privacy.maxBodyBytes == null && privacy.urlLimits.isEmpty)
    return own.urlLimits;
  final merged = {
    for (final e in own.urlLimits.entries) e.key: capped(e.value),
  };
  if (privacy.urlLimits.isEmpty) return merged;
  for (final entry in privacy.urlLimits.entries) {
    // Never above what the app allows for the URLs it has no limit for.
    final value = math.min(entry.value, maxBody);
    merged[entry.key] = math.min(merged[entry.key] ?? value, value);
  }
  final entries =
      merged.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
  return Map.fromEntries(entries);
}
