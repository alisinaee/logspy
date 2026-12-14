import 'dart:io';

import 'package:logspy/src/cli/doctor.dart';

Future<void> main(List<String> args) async {
  exitCode = await runDoctor(args);
}
