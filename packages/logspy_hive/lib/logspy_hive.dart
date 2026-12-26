/// Read-only Hive storage adapter for LOGSPY.
///
/// ```dart
/// LogSpyIntegration.registerStorageProvider(
///   LogSpyHiveStorageProvider(box: myBox),
/// );
/// ```
library;

import 'package:hive/hive.dart';
import 'package:logspy/integration.dart';

/// Exposes one Hive [BoxBase] to LOGSPY's Storage tab and web panel.
///
/// Keys and values are automatically passed through LOGSPY's redaction rules.
class LogSpyHiveStorageProvider implements LogSpyStorageProvider {
  /// Creates a storage provider for [box].
  LogSpyHiveStorageProvider({required this.box, this.maxEntries = 200});

  /// The open Hive box to inspect.
  final BoxBase<dynamic> box;

  /// Maximum entries read per refresh so huge boxes never stall the UI.
  final int maxEntries;

  @override
  String get id => 'hive:${box.name}';

  @override
  String get label => 'Hive (${box.name})';

  @override
  Future<Map<String, Object?>> read() async {
    if (!box.isOpen) return const {};
    final out = <String, Object?>{};
    var count = 0;
    for (final key in box.keys) {
      if (count >= maxEntries) break;
      Object? value;
      if (box is Box<dynamic>) {
        value = (box as Box<dynamic>).get(key);
      } else if (box is LazyBox<dynamic>) {
        value = await (box as LazyBox<dynamic>).get(key);
      }
      out['$key'] = value;
      count++;
    }
    return out;
  }
}
