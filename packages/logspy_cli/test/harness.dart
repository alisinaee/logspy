import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:logspy_cli/src/io.dart';
import 'package:logspy_cli/src/runner.dart';

import '../../logspy_mcp/test/fake_server.dart';

export '../../logspy_mcp/test/fake_server.dart';

/// What one command line did.
class Result {
  Result(this.code, this.out, this.err);
  final int code;
  final String out;
  final String err;

  Object? get json => jsonDecode(out);
  List<Object?> get lines => [
    for (final l in const LineSplitter().convert(out)) jsonDecode(l),
  ];
}

/// A fake server, a temporary project and config folder, and a fake process.
class Harness {
  Harness._(this.fake, this.dir);

  /// With [password] the server wants one and the environment holds it.
  static Future<Harness> start({String? password}) async {
    final h = Harness._(
      await FakeServer.start(password: password),
      Directory.systemTemp.createTempSync('logspy_cli_'),
    );
    if (password != null) h.env['LOGSPY_PASSWORD'] = password;
    return h;
  }

  final FakeServer fake;
  final Directory dir;

  /// Extra environment variables.
  final Map<String, String> env = {};

  /// Answers to prompts, in order. Null means no terminal.
  List<String>? answers;

  /// Programs that were run.
  final List<List<String>> ran = [];

  /// How a program behaves.
  Future<int> Function(List<String> command, StringSink? output) program =
      (_, _) async => 0;

  /// Files on the internet, by address.
  final Map<String, List<int>> web = {};

  /// Ports that something else holds.
  final Set<int> takenPorts = {};

  /// The addresses of this computer.
  List<String> addresses = ['169.254.3.4', '10.8.0.2', '192.168.1.20'];

  /// Arguments the MCP server was started with.
  List<String>? mcpArgs;

  Completer<void> interrupt = Completer<void>();

  String get project => '${dir.path}/project';

  File file(String relative) => File('$project/$relative');

  Future<void> stop() async {
    await fake.stop();
    dir.deleteSync(recursive: true);
  }

  CliIo io(StringSink out, StringSink err, {bool colors = false}) {
    Directory(project).createSync();
    return CliIo(
      out: out,
      err: err,
      env: {'XDG_CONFIG_HOME': '${dir.path}/config', ...env},
      workingDirectory: project,
      outIsTerminal: colors,
      inputIsTerminal: answers != null,
      readLine: () => answers!.removeAt(0),
      readSecret: () => answers!.removeAt(0),
      interrupted: () => interrupt.future,
      exec: (command, {workingDirectory, output, stop}) async {
        ran.add(command);
        return program(command, output);
      },
      serveMcp: (args, env) async {
        mcpArgs = args;
        return 0;
      },
      download:
          (url) async =>
              web['$url'] ?? (throw HttpException('HTTP 404', uri: url)),
      addresses: () async => addresses,
      portIsFree: (port) async => !takenPorts.contains(port),
    );
  }

  /// Runs `logspy [args]` against the fake server.
  Future<Result> call(
    List<String> args, {
    bool server = true,
    bool colors = false,
  }) async {
    final out = StringBuffer();
    final err = StringBuffer();
    final code = await runLogspy([
      if (server) ...['--server', fake.server],
      ...args,
    ], io(out, err, colors: colors));
    return Result(code, '$out', '$err');
  }

  /// Runs a command that keeps going: [during] happens, then Ctrl+C.
  Future<Result> follow(
    List<String> args, {
    required Future<void> Function() during,
  }) async {
    interrupt = Completer<void>();
    final running = call(args);
    await Future<void>.delayed(const Duration(milliseconds: 700));
    await during();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    interrupt.complete();
    return running;
  }
}
