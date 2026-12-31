// Logs Drift SQL statements, durations, and errors in LOGSPY.
//
// Run it with:
//   flutter run --dart-define=LOGSPY_ENABLED=true --dart-define=LOGSPY_SERVER=192.168.1.20:6752
// ignore_for_file: public_member_api_docs
import 'package:drift/drift.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy_drift/logspy_drift.dart';

QueryExecutor loggedExecutor(QueryExecutor executor) =>
    executor.interceptWith(LogSpyDriftInterceptor());

Future<void> main() => LogSpy.run(() async {
      // Pass loggedExecutor(yourNativeOrWebExecutor) to your Drift database.
      final interceptor = LogSpyDriftInterceptor();
      assert(interceptor.includeArgs == false);
    });
