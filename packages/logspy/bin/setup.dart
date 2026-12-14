import 'dart:io';

import 'package:logspy/src/cli/setup.dart';

Future<void> main(List<String> args) async {
  exitCode = await runSetup(args);
}
