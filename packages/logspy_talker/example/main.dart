// Sends Talker logs to LOGSPY.
//
// Run it with:
//   flutter run --dart-define=LOGSPY_ENABLED=true --dart-define=LOGSPY_SERVER=192.168.1.20:6752
// ignore_for_file: public_member_api_docs
import 'package:logspy/logspy.dart';
import 'package:logspy_talker/logspy_talker.dart';
import 'package:talker/talker.dart';

Future<void> main() => LogSpy.run(() async {
      final talker = Talker();
      LogSpyTalker.attach(talker);
      talker.info('Hello from Talker');
    });
