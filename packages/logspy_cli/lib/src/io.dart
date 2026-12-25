import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:logspy_mcp/logspy_mcp.dart' as mcp;

/// Runs a program. With [output] its stdout and stderr are written there line
/// by line, without it the program gets this terminal.
typedef Exec =
    Future<int> Function(
      List<String> command, {
      String? workingDirectory,
      StringSink? output,
    });

/// Everything the commands touch outside themselves, so tests can replace it.
class CliIo {
  CliIo({
    required this.out,
    required this.err,
    this.env = const {},
    this.workingDirectory = '.',
    this.outIsTerminal = false,
    this.inputIsTerminal = false,
    this.isWindows = false,
    this.isMacOS = false,
    required this.readLine,
    required this.readSecret,
    required this.interrupted,
    required this.exec,
    required this.serveMcp,
  });

  /// The real process.
  factory CliIo.system() => CliIo(
    out: stdout,
    err: stderr,
    env: Platform.environment,
    workingDirectory: Directory.current.path,
    outIsTerminal: stdout.hasTerminal,
    inputIsTerminal: _canPrompt(),
    isWindows: Platform.isWindows,
    isMacOS: Platform.isMacOS,
    readLine: stdin.readLineSync,
    readSecret: () {
      stdin.echoMode = false;
      try {
        return stdin.readLineSync();
      } finally {
        stdin.echoMode = true;
      }
    },
    interrupted: _interrupted,
    exec: _exec,
    serveMcp: (args, env) => mcp.run(args, env: env),
  );

  final StringSink out;
  final StringSink err;
  final Map<String, String> env;
  final String workingDirectory;
  final bool outIsTerminal;
  final bool inputIsTerminal;
  final bool isWindows;
  final bool isMacOS;
  final String? Function() readLine;
  final String? Function() readSecret;

  /// Completes on Ctrl+C, or when whoever reads the output goes away.
  final Future<void> Function() interrupted;
  final Exec exec;

  /// Runs the MCP server until its input closes.
  final Future<int> Function(List<String> args, Map<String, String> env)
  serveMcp;
}

// Dart takes /dev/null for a terminal; only a real one has an echo mode.
bool _canPrompt() {
  if (!stdin.hasTerminal) return false;
  try {
    stdin.echoMode;
    return true;
  } on StdinException {
    return false;
  }
}

Future<void> _interrupted() {
  final done = Completer<void>();
  void finish() {
    if (!done.isCompleted) done.complete();
  }

  ProcessSignal.sigint.watch().listen((_) => finish());
  if (!Platform.isWindows) {
    ProcessSignal.sigterm.watch().listen((_) => finish());
  }
  unawaited(stdout.done.then((_) => finish(), onError: (Object _) => finish()));
  return done.future;
}

Future<int> _exec(
  List<String> command, {
  String? workingDirectory,
  StringSink? output,
}) async {
  final process = await Process.start(
    command.first,
    command.sublist(1),
    workingDirectory: workingDirectory,
    mode:
        output == null
            ? ProcessStartMode.inheritStdio
            : ProcessStartMode.normal,
  );
  if (output != null) {
    Future<void> pipe(Stream<List<int>> stream) => stream
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .forEach(output.writeln);
    await Future.wait([pipe(process.stdout), pipe(process.stderr)]);
  }
  return process.exitCode;
}
