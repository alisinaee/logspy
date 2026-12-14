/// MCP server that lets AI agents read live data from LOGSPY devices.
library;

import 'dart:async';
import 'dart:io';

import 'package:args/args.dart';
import 'package:dart_mcp/stdio.dart';

import 'src/api.dart';
import 'src/server.dart';
import 'src/session.dart';
import 'src/tools.dart';

export 'src/api.dart' show LogspyApi, LogspyException;
export 'src/format.dart';
export 'src/recording.dart';
export 'src/server.dart' show LogspyMcpServer, runTool;
export 'src/session.dart' show RoomCache, RoomSession, SessionManager;
export 'src/tools.dart' show LogspyTools;

ArgParser buildParser() =>
    ArgParser()
      ..addOption(
        'server',
        abbr: 's',
        help: 'LOGSPY server as host:port. Env: LOGSPY_SERVER.',
      )
      ..addFlag('ssl', negatable: false, help: 'Use https and wss.')
      ..addOption('password', help: 'Server password. Env: LOGSPY_PASSWORD.')
      ..addFlag('help', abbr: 'h', negatable: false, help: 'Show this help.');

/// Entry point used by `bin/logspy_mcp.dart`. Returns an exit code when the
/// arguments are wrong, otherwise runs until stdin closes.
Future<int> run(List<String> args, {Map<String, String>? env}) async {
  final environment = env ?? Platform.environment;
  final parser = buildParser();
  ArgResults results;
  try {
    results = parser.parse(args);
  } on FormatException catch (e) {
    stderr.writeln('${e.message}\n\n${parser.usage}');
    return 64;
  }
  if (results.flag('help')) {
    stderr.writeln(
      'logspy_mcp: MCP server for LOGSPY (stdio).\n\n${parser.usage}',
    );
    return 0;
  }
  final server =
      (results.option('server') ?? environment['LOGSPY_SERVER'] ?? '').trim();
  if (server.isEmpty) {
    stderr.writeln(
      'Missing --server host:port (or LOGSPY_SERVER).\n\n'
      '${parser.usage}',
    );
    return 64;
  }
  final password = results.option('password') ?? environment['LOGSPY_PASSWORD'];
  final api = LogspyApi(
    server: server,
    ssl: results.flag('ssl'),
    password: (password == null || password.isEmpty) ? null : password,
  );
  final tools = LogspyTools(api, SessionManager(api));
  final mcp = LogspyMcpServer(
    stdioChannel(input: stdin, output: stdout),
    tools,
  );
  logErr('serving $server over stdio');
  await mcp.done;
  await tools.sessions.dispose();
  return 0;
}
