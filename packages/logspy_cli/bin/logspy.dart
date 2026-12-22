import 'dart:io';

import 'package:logspy_cli/logspy_cli.dart';

Future<void> main(List<String> args) async {
  final code = await run(args);
  try {
    // A flush of a closed pipe may never finish.
    const limit = Duration(seconds: 2);
    await stdout.flush().timeout(limit);
    await stderr.flush().timeout(limit);
  } catch (_) {
    // The reader went away, for example `logspy logs ... | head`.
  }
  exit(code);
}
