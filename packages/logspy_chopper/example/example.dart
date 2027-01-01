// Shows every Chopper request in LOGSPY.
//
// Run it with:
//   flutter run --dart-define=LOGSPY_ENABLED=true --dart-define=LOGSPY_SERVER=192.168.1.20:6752
// ignore_for_file: public_member_api_docs
import 'package:chopper/chopper.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy_chopper/logspy_chopper.dart';

Future<void> main() => LogSpy.run(() async {
      final chopper = ChopperClient(
        baseUrl: Uri.parse('https://example.com'),
        interceptors: const [LogSpyChopperInterceptor()],
      );
      try {
        await chopper.get<dynamic, dynamic>(Uri.parse('/'));
      } finally {
        chopper.dispose();
      }
    });
