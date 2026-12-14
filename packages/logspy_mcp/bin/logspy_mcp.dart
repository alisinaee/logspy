import 'dart:io';

import 'package:logspy_mcp/logspy_mcp.dart';

Future<void> main(List<String> args) async {
  exit(await run(args));
}
