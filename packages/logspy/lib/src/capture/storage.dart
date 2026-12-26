import 'package:shared_preferences/shared_preferences.dart';

import '../core/config.dart';
import '../core/runtime.dart';
import '../format/redact_body.dart';
import '../format/scrubber.dart';
import '../format/text.dart';
import '../rules/storage_value.dart';

/// A read-only storage backend that feeds LOGSPY's Storage tab and panel.
///
/// Register providers via `LogSpyIntegration.registerStorageProvider`.
/// Every key and value returned by [read] is automatically passed through
/// LOGSPY's redaction rules (`redactBodyKeys`, `redactPatterns`, and
/// `redactor`) before being shown or sent.
abstract interface class LogSpyStorageProvider {
  /// Stable unique identifier (e.g. `'shared_preferences_async'`, `'hive'`).
  String get id;

  /// Short human-readable label displayed with the provider's entries.
  String get label;

  /// Reads all key-value pairs to inspect. Never modify app data here.
  Future<Map<String, Object?>> read();
}

/// Built-in [LogSpyStorageProvider] backed by `SharedPreferencesAsync`.
class LogSpyAsyncSharedPreferencesProvider implements LogSpyStorageProvider {
  /// Creates a provider reading from [prefs], or a default
  /// [SharedPreferencesAsync] instance.
  LogSpyAsyncSharedPreferencesProvider([SharedPreferencesAsync? prefs])
      : _prefs = prefs ?? SharedPreferencesAsync();

  final SharedPreferencesAsync _prefs;

  @override
  String get id => 'shared_preferences_async';

  @override
  String get label => 'SharedPreferencesAsync';

  @override
  Future<Map<String, Object?>> read() => _prefs.getAll();
}

final Map<String, LogSpyStorageProvider> _providers = {};

/// Registers a [LogSpyStorageProvider]. Replaces any existing provider with the
/// same [LogSpyStorageProvider.id].
void registerStorageProvider(LogSpyStorageProvider provider) {
  _providers[provider.id] = provider;
}

/// Removes a previously registered [LogSpyStorageProvider] by [id].
void unregisterStorageProvider(String id) {
  _providers.remove(id);
}

/// Registered storage providers in insertion order (for tests and inspection).
List<LogSpyStorageProvider> get registeredStorageProviders => List.unmodifiable(_providers.values);

/// Clears all registered storage providers. Intended for tests.
void clearStorageProviders() => _providers.clear();

/// SharedPreferences (plus any registered [LogSpyStorageProvider]s) as the
/// panel's `AppStorage` storage. Read-only.
///
/// Values with one of [redactKeys] as their name, or at the end of their name,
/// are hidden, and so are the fields with such a name in a value that holds
/// JSON. [redactor] sees every value that is left.
Future<Map<String, Object?>> readStorage({
  required Set<String> redactKeys,
  LogSpyRedactor? redactor,
}) async {
  // The server's rules, also for the viewer, which passes the app's own.
  final runtime = LogSpyRuntime.instance;
  final rules = runtime?.scrubber ?? LogSpyScrubber(const LogSpyCapture());
  final names = {
    ...redactKeys,
    ...?runtime?.capture.redactBodyKeys,
  };
  final secret = SecretNames(names);
  final entries = <Map<String, String>>[];

  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final keys = prefs.getKeys().toList()..sort();
    for (final key in keys) {
      if (key.startsWith('logspy.')) continue;
      entries.add({
        'name': wellFormed(rules.patterns(key)),
        'value': wellFormed(storedValue(key, '${prefs.get(key)}', secret, names, rules, redactor)),
      });
    }
  } catch (_) {
    // Continue to registered providers even if legacy SharedPreferences fails.
  }

  final activeProviders = <LogSpyStorageProvider>[
    if ((runtime?.capture.sharedPreferencesAsync ?? false) &&
        !_providers.containsKey('shared_preferences_async'))
      LogSpyAsyncSharedPreferencesProvider(),
    ..._providers.values,
  ];

  for (final provider in activeProviders) {
    try {
      final raw = await provider.read();
      final keys = raw.keys.toList()..sort();
      final prefix = provider.label.trim().isEmpty ? provider.id : provider.label;
      for (final key in keys) {
        if (key.startsWith('logspy.')) continue;
        final safeKey = wellFormed(rules.patterns(key));
        final displayKey = '[$prefix] $safeKey';
        // Redact using the unprefixed key so secret-name matching still works.
        final safeValue =
            wellFormed(storedValue(key, '${raw[key]}', secret, names, rules, redactor));
        entries.add({'name': displayKey, 'value': safeValue});
      }
    } catch (_) {
      // One failing provider must never break the rest of storage inspection.
    }
  }

  return {
    'type': 'AppStorage',
    'action': 'get',
    'data': entries,
  };
}
