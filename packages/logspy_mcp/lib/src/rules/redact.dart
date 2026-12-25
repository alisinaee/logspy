// GENERATED CODE. DO NOT EDIT BY HAND.
// Copied by tool/gen_settings.dart from packages/logspy/lib/src/rules/redact.dart.
// Formatted here at 80 columns.
// ignore_for_file: curly_braces_in_flow_control_structures

import 'redact_body.dart';

/// Replaces values of secret headers with `<redacted>` before they leave the
/// device. [names] match header names without regard to case. In the other
/// headers, secret [queryParams] inside a URL are replaced.
List<MapEntry<String, String>> redactHeaders(
  Iterable<MapEntry<String, String>> headers,
  Set<String> names, {
  Set<String> queryParams = const {},
}) {
  final lower = {for (final name in names) name.toLowerCase()};
  return [
    for (final h in headers)
      lower.contains(h.key.toLowerCase())
          ? MapEntry(h.key, redacted)
          : MapEntry(h.key, redactUrlsInText(h.value, queryParams)),
  ];
}
