/// Replaces values of secret headers with `<redacted>` before they leave the
/// device. [names] match header names without regard to case.
List<MapEntry<String, String>> redactHeaders(
  Iterable<MapEntry<String, String>> headers,
  Set<String> names,
) {
  final lower = {for (final name in names) name.toLowerCase()};
  return [
    for (final h in headers)
      lower.contains(h.key.toLowerCase()) ? MapEntry(h.key, '<redacted>') : h,
  ];
}
