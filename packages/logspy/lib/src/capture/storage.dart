import 'package:shared_preferences/shared_preferences.dart';

import '../format/redact_body.dart';
import '../format/text.dart';

/// SharedPreferences as the panel's `AppStorage` storage. Read-only.
///
/// Values with one of [redactKeys] as their name are hidden, and so are the
/// fields with such a name in a value that holds JSON.
Future<Map<String, Object?>> readStorage({
  required Set<String> redactKeys,
  LogSpyRedactor? redactor,
}) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  final keys = prefs.getKeys().toList()..sort();
  final secret = SecretNames(redactKeys);
  return {
    'type': 'AppStorage',
    'action': 'get',
    'data': [
      for (final key in keys)
        if (!key.startsWith('logspy.'))
          {
            'name': wellFormed(key),
            'value': wellFormed(_safeValue(key, '${prefs.get(key)}', secret, redactKeys, redactor)),
          },
    ],
  };
}

final RegExp _nameParts = RegExp('[./:]');

String _safeValue(
  String key,
  String value,
  SecretNames secret,
  Set<String> keys,
  LogSpyRedactor? redactor,
) {
  // That nothing is stored is worth knowing, and no secret.
  if (value.isEmpty) return value;
  // Also `auth.token` and `user:token`.
  if (secret.contains(key) || secret.contains(key.split(_nameParts).last)) return redacted;
  return redactBody(value, url: Uri(), keys: keys, redactor: redactor) ?? value;
}
