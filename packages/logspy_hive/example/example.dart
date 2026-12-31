// Exposes a Hive box in LOGSPY's Storage view with automatic redaction.
//
// Run it with:
//   flutter run --dart-define=LOGSPY_ENABLED=true --dart-define=LOGSPY_SERVER=192.168.1.20:6752
// ignore_for_file: public_member_api_docs
import 'package:hive/hive.dart';
import 'package:logspy/integration.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy_hive/logspy_hive.dart';

Future<void> main() => LogSpy.run(() async {
      Hive.init('.');
      final box = await Hive.openBox<dynamic>('settings');
      LogSpyIntegration.registerStorageProvider(
        LogSpyHiveStorageProvider(box: box),
      );
      await box.put('theme', 'dark');
    });
