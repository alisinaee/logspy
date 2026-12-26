// ignore_for_file: public_member_api_docs
import 'package:logging/logging.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy_logging/logspy_logging.dart';

Future<void> main() => LogSpy.run(() async {
      LogSpyLogging.attach();
      Logger('app').info('Hello from package:logging');
    });
