import 'package:shared_preferences/shared_preferences.dart';

import '../core/config.dart';
import '../core/runtime.dart';
import '../format/redact_body.dart';
import '../format/scrubber.dart';
import '../format/text.dart';
import '../rules/storage_value.dart';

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
                wellFormed(storedValue(key, '${prefs.get(key)}', secret, names, rules, redactor)),
          },
    ],
  };
}
