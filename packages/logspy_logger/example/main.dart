// ignore_for_file: public_member_api_docs
import 'package:logger/logger.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy_logger/logspy_logger.dart';

Future<void> main() => LogSpy.run(() async {
      final logger = Logger(output: LogSpyLogOutput(inner: ConsoleOutput()));
      logger.i('Hello from package:logger');
    });
