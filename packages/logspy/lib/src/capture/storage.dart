import 'package:shared_preferences/shared_preferences.dart';

import '../format/text.dart';

/// SharedPreferences as the panel's `AppStorage` storage. Read-only.
Future<Map<String, Object?>> readStorage() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  final keys = prefs.getKeys().toList()..sort();
  return {
    'type': 'AppStorage',
    'action': 'get',
    'data': [
      for (final key in keys)
        if (!key.startsWith('logspy.'))
          {'name': wellFormed(key), 'value': wellFormed('${prefs.get(key)}')},
    ],
  };
}
