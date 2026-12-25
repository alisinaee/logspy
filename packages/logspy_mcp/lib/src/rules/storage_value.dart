// GENERATED CODE. DO NOT EDIT BY HAND.
// Copied by tool/gen_settings.dart from packages/logspy/lib/src/rules/storage_value.dart.
// Formatted here at 80 columns.
// ignore_for_file: curly_braces_in_flow_control_structures

/// How a stored value is hidden. Pure Dart, so the server's Lab runs the same
/// rules.
library;

import 'redact_body.dart';
import 'scrubber.dart';

// The humps of `fcmToken` and of `APIKey`. Found without lookbehind, which
// Safari before 16.4 cannot read.
final RegExp _hump = RegExp(r'(\p{Ll}|\p{N})(\p{Lu})', unicode: true);
final RegExp _acronym = RegExp(r'(\p{Lu})(\p{Lu}\p{Ll})', unicode: true);
final RegExp _wordBreak = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

List<String> _words(String name) {
  String apart(Match m) => '${m[1]} ${m[2]}';
  return name
      .replaceAllMapped(_hump, apart)
      .replaceAllMapped(_acronym, apart)
      .split(_wordBreak)
      .where((word) => word.isNotEmpty)
      .toList();
}

// The whole name, or its last words: `user_token` and `maps_api_key`, not
// `token_expiry`.
bool _secretName(String name, SecretNames secret) {
  if (secret.contains(name)) return true;
  final words = _words(name);
  for (var i = 0; i < words.length; i++) {
    if (secret.contains(words.sublist(i).join())) return true;
  }
  return false;
}

/// What the device sends for the stored [value] of [key].
String storedValue(
  String key,
  String value,
  SecretNames secret,
  Set<String> keys,
  LogSpyScrubber rules,
  LogSpyRedactor? redactor,
) {
  // That nothing is stored is worth knowing, and no secret.
  if (value.isEmpty) return value;
  if (_secretName(key, secret)) return redacted;
  return redactBody(
        value,
        url: Uri(),
        keys: keys,
        patterns: rules.patterns,
        redactor: redactor,
      ) ??
      value;
}
