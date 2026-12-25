import 'package:shared_preferences/shared_preferences.dart';

import '../core/config.dart';
import '../core/runtime.dart';
import '../format/redact_body.dart';
import '../format/scrubber.dart';
import '../format/text.dart';

/// SharedPreferences as the panel's `AppStorage` storage. Read-only.
///
/// Values with one of [redactKeys] as their name, or at the end of their name,
/// are hidden, and so are the fields with such a name in a value that holds
/// JSON. [redactor] sees every value that is left.
Future<Map<String, Object?>> readStorage({
  required Set<String> redactKeys,
  LogSpyRedactor? redactor,
}) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  final keys = prefs.getKeys().toList()..sort();
  // The server's rules, also for the viewer, which passes the app's own.
  final rules = LogSpyRuntime.instance?.scrubber ?? LogSpyScrubber(const LogSpyCapture());
  final names = {
    ...redactKeys,
    ...?LogSpyRuntime.instance?.capture.redactBodyKeys,
  };
  final secret = SecretNames(names);
  return {
    'type': 'AppStorage',
    'action': 'get',
    'data': [
      for (final key in keys)
        if (!key.startsWith('logspy.'))
          {
            'name': wellFormed(rules.patterns(key)),
            'value':
                wellFormed(_safeValue(key, '${prefs.get(key)}', secret, names, rules, redactor)),
          },
    ],
  };
}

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

String _safeValue(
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
  return redactBody(value, url: Uri(), keys: keys, patterns: rules.patterns, redactor: redactor) ??
      value;
}
