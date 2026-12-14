/// Replaces values of secret headers with `<redacted>` before they leave the
/// device. [names] are lower case.
List<MapEntry<String, String>> redactHeaders(
  Iterable<MapEntry<String, String>> headers,
  Set<String> names,
) {
  return [
    for (final h in headers)
      names.contains(h.key.toLowerCase()) ? MapEntry(h.key, '<redacted>') : h,
  ];
}
