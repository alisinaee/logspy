import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';
import 'dart:typed_data';

import 'package:logspy_mcp/logspy_mcp.dart' as mcp;

/// Runs a program. With [output] its stdout and stderr are written there line
/// by line, without it the program gets this terminal. When [stop] completes
/// the program is told to end.
typedef Exec =
    Future<int> Function(
      List<String> command, {
      String? workingDirectory,
      StringSink? output,
      Future<void>? stop,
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
    this.platform = 'linux-x64',
    required this.download,
    required this.addresses,
    required this.portIsFree,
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
    platform: '${Abi.current()}'.replaceFirst('_', '-'),
    download: _download,
    addresses: _addresses,
    portIsFree: _portIsFree,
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

  /// System and processor, such as `macos-arm64`.
  final String platform;

  /// Reads a file from the internet.
  final Future<List<int>> Function(Uri url) download;

  /// The IPv4 addresses of this computer.
  final Future<List<String>> Function() addresses;

  /// Whether a server can listen on a port.
  final Future<bool> Function(int port) portIsFree;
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
  Future<void>? stop,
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
  unawaited(stop?.then((_) => process.kill()));
  if (output != null) {
    Future<void> pipe(Stream<List<int>> stream) => stream
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .forEach(output.writeln);
    await Future.wait([pipe(process.stdout), pipe(process.stderr)]);
  }
  return process.exitCode;
}

Future<List<int>> _download(Uri url) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  try {
    final response = await (await client.getUrl(url)).close();
    if (response.statusCode != 200) {
      throw HttpException('HTTP ${response.statusCode}', uri: url);
    }
    final bytes = BytesBuilder(copy: false);
    // A connection that says nothing for this long is broken.
    await response.timeout(const Duration(seconds: 60)).forEach(bytes.add);
    return bytes.takeBytes();
  } finally {
    client.close(force: true);
  }
}

Future<List<String>> _addresses() async => [
  for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4))
    for (final a in i.addresses) a.address,
];

Future<bool> _portIsFree(int port) async {
  // Both, because another program may hold only one of them.
  for (final address in [
    InternetAddress.anyIPv4,
    InternetAddress.loopbackIPv4,
  ]) {
    try {
      await (await ServerSocket.bind(address, port)).close();
    } on SocketException {
      return false;
    }
  }
  return true;
}
