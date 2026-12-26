import 'dart:io';

import 'package:args/args.dart';
import 'package:args/command_runner.dart';
import 'package:logspy_mcp/client.dart';

import '../base.dart';
import '../config.dart';
import '../version.dart';

/// The server image and the container `logspy server` manages.
const serverImage = 'ghcr.io/alisinaee/logspy-server';
const containerName = 'logspy';

/// Opens [url] in the system browser, or prints a note and returns 1.
Future<int> openUrlInBrowser(Cli cli, String url) async {
  final command =
      cli.io.isWindows
          ? ['rundll32', 'url.dll,FileProtocolHandler', url]
          : [cli.io.isMacOS ? 'open' : 'xdg-open', url];
  try {
    if (await cli.io.exec(command, output: StringBuffer()) == 0) return 0;
  } on ProcessException {
    // Reported below.
  }
  cli.note('Could not open a browser. Open the address above.');
  return 1;
}

class OpenCommand extends LogspyCommand {
  OpenCommand(super.cli) {
    argParser.addFlag(
      'print',
      negatable: false,
      help: 'Only print the address.',
    );
  }

  @override
  String get name => 'open';

  @override
  String get description => 'Open the web panel, or one device, in a browser.';

  @override
  List<Positional> get positionals => const [
    Positional('device', 'Device to open.', required: false),
  ];

  @override
  List<int> get exitCodes => const [0, 1, 2, 64];

  @override
  Future<int> execute() async {
    final device =
        values.isEmpty ? null : await cli.client.device(values.first);
    final url = '${cli.client.panelUrl(device)}';
    cli.line(url);
    if (device?.hasSecret ?? false) {
      cli.note('This room has a secret: open it from the list.');
    }
    if (flag('print')) return 0;
    return openUrlInBrowser(cli, url);
  }
}

/// Passes every line of a program through the control code filter.
class _Clean implements StringSink {
  _Clean(this.cli);

  final Cli cli;

  @override
  void writeln([Object? object = '']) => cli.line('$object');

  @override
  void write(Object? object) => cli.line('$object');

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) =>
      cli.line(objects.join(separator));

  @override
  void writeCharCode(int charCode) => cli.line(String.fromCharCode(charCode));
}

abstract class _ServerCommand extends LogspyCommand {
  _ServerCommand(super.cli) {
    argParser.addFlag(
      'dry-run',
      negatable: false,
      help: 'Only print the docker commands.',
    );
  }

  bool get dryRun => flag('dry-run');

  Future<int> docker(List<String> args, {StringSink? output}) async {
    try {
      return await cli.io.exec(['docker', ...args], output: output);
    } on ProcessException {
      throw LogspyException(
        'docker was not found. Install Docker (https://docs.docker.com/get-docker/) '
        'and start it, then run this again. The LOGSPY server runs from the '
        'image $serverImage. Without docker: logspy server run',
      );
    }
  }

  void show(List<String> args) => cli.line(['docker', ...args].join(' '));

  /// The state of the container, or null when there is none.
  Future<String?> state() async {
    final out = StringBuffer();
    final code = await docker([
      'ps',
      '--all',
      '--filter',
      'name=^/?$containerName\$',
      '--format',
      '{{.State}}',
    ], output: out);
    if (code != 0) {
      throw LogspyException(
        'docker failed. Is it running?\n${out.toString().trim()}',
      );
    }
    final text = out.toString().trim();
    return text.isEmpty ? null : text.split('\n').first;
  }
}

class ServerStartCommand extends _ServerCommand {
  ServerStartCommand(super.cli);

  static const _run = [
    'run',
    '-d',
    '-p',
    '6752:6752',
    '--name',
    containerName,
    '$serverImage:latest',
  ];

  @override
  String get name => 'start';

  @override
  String get description => 'Start the LOGSPY server with docker.';

  @override
  Future<int> execute() async {
    if (dryRun) {
      show(_run);
      return 0;
    }
    final current = await state();
    if (current == 'running') {
      cli.note('The server is already running.');
      return 0;
    }
    final code = await docker(
      current == null ? _run : ['start', containerName],
      output: _Clean(cli),
    );
    if (code != 0) return 1;
    cli.note(
      'Panel: http://localhost:6752 . Save it with `logspy use localhost:6752`.',
    );
    return 0;
  }
}

class ServerStopCommand extends _ServerCommand {
  ServerStopCommand(super.cli);

  @override
  String get name => 'stop';

  @override
  String get description => 'Stop the server container. Its data stays.';

  @override
  List<int> get exitCodes => const [0, 1, 2, 64];

  @override
  Future<int> execute() async {
    if (dryRun) {
      show(['stop', containerName]);
      return 0;
    }
    if (await state() == null) {
      cli.note('There is no container named $containerName.');
      return 2;
    }
    return await docker(['stop', containerName], output: _Clean(cli)) == 0
        ? 0
        : 1;
  }
}

class ServerStatusCommand extends _ServerCommand {
  ServerStatusCommand(super.cli) {
    addJson();
  }

  @override
  String get name => 'status';

  @override
  String get description => 'Say whether the server container runs.';

  @override
  List<int> get exitCodes => const [0, 1, 2, 64];

  @override
  Future<int> execute() async {
    if (dryRun) {
      show([
        'ps',
        '--all',
        '--filter',
        'name=^/?$containerName\$',
        '--format',
        '{{.State}}',
      ]);
      return 0;
    }
    final current = await state();
    if (asJson) {
      cli.json({'container': containerName, 'state': current ?? 'missing'});
    } else {
      cli.line(
        current == null
            ? 'No server container. Start one with `logspy server start`, or run the '
                'server without docker with `logspy server run`.'
            : 'Container $containerName: $current',
      );
    }
    return current == null ? 2 : 0;
  }
}

class ServerLogsCommand extends _ServerCommand {
  ServerLogsCommand(super.cli) {
    argParser
      ..addFlag(
        'follow',
        abbr: 'f',
        negatable: false,
        help: 'Keep printing new lines.',
      )
      ..addOption('tail', defaultsTo: '100', help: 'Lines of history.');
  }

  @override
  String get name => 'logs';

  @override
  String get description => 'Show the server container logs.';

  @override
  List<int> get exitCodes => const [0, 1, 2, 64];

  @override
  Future<int> execute() async {
    final args = [
      'logs',
      '--tail',
      '${number('tail')}',
      if (flag('follow')) '--follow',
      containerName,
    ];
    if (dryRun) {
      show(args);
      return 0;
    }
    if (await state() == null) {
      cli.note('There is no container named $containerName.');
      return 2;
    }
    // Ctrl+C reaches docker too, which then ends.
    final stop = cli.io.interrupted();
    var stopped = false;
    final code = await Future.any([
      docker(args, output: _Clean(cli)),
      stop.then((_) {
        stopped = true;
        return 0;
      }),
    ]);
    return code == 0 || stopped ? 0 : 1;
  }
}

class UseCommand extends LogspyCommand {
  UseCommand(super.cli);

  @override
  String get name => 'use';

  @override
  String get description =>
      'Save the default server. Passwords are never saved.';

  @override
  List<Positional> get positionals => const [
    Positional('server', 'host:port or URL. Add --ssl for https.'),
  ];

  @override
  Future<int> execute() async {
    final server = values.first.trim();
    final uri = Uri.tryParse(
      server.contains('://') ? server : 'http://$server',
    );
    if (server.contains('@')) {
      usageException(
        'Leave the user and password out of the address. Set LOGSPY_PASSWORD '
        'instead.',
      );
    }
    if (uri == null || uri.host.isEmpty || uri.hasQuery || uri.hasFragment) {
      usageException('Not a server address. Use host:port.');
    }
    final file = cli.configFile;
    if (file == null) {
      cli.note('No home folder to save in. Set LOGSPY_SERVER instead.');
      return 1;
    }
    Config(server: server, ssl: cli.sslOption).save(file);
    cli.note('Saved to ${file.path}');
    cli.line(oneLine(server));
    return 0;
  }
}

/// `setup` and `doctor`: the logspy package's own tools, run in the app.
class AppToolCommand extends LogspyCommand {
  AppToolCommand(super.cli, this.name, this.description);

  @override
  final String name;

  @override
  final String description;

  @override
  final ArgParser argParser = ArgParser.allowAnything();

  @override
  bool get passthrough => true;

  @override
  Future<int> execute() async {
    if (!File('${cli.io.workingDirectory}/pubspec.yaml').existsSync() &&
        !argResults!.arguments.any((a) => a.startsWith('--project-dir'))) {
      cli.note('No pubspec.yaml here. Run this in your Flutter app folder.');
      return 1;
    }
    final own = argResults!.arguments;
    // The user's own --server goes before the one the CLI knows.
    final (:server, :ssl) =
        own.any((a) => a == '--server' || a.startsWith('--server='))
            ? (server: null, ssl: cli.sslOption)
            : cli.resolveServer();
    final command = [
      'dart',
      'run',
      'logspy:$name',
      if (server != null) ...['--server', server],
      if (ssl && !own.contains('--ssl')) '--ssl',
      ...own,
    ];
    try {
      return await cli.io.exec(
        command,
        workingDirectory: cli.io.workingDirectory,
      );
    } on ProcessException {
      cli.note('dart was not found on your PATH.');
      return 1;
    }
  }
}

class McpCommand extends LogspyCommand {
  McpCommand(super.cli) {
    argParser.addFlag(
      'allow-control',
      negatable: false,
      help: 'Also offer the tools that change a device.',
    );
  }

  @override
  String get name => 'mcp';

  @override
  String get description => 'Run the MCP server on stdin and stdout.';

  @override
  Future<int> execute() {
    final (:server, :ssl) = cli.resolveServer();
    if (server == null) {
      throw UsageException('No server. Pass --server host:port.', usage);
    }
    return cli.io.serveMcp([
      '--server',
      server,
      if (ssl) '--ssl',
      if (flag('allow-control')) '--allow-control',
    ], cli.io.env);
  }
}

class VersionCommand extends LogspyCommand {
  VersionCommand(super.cli) {
    addJson();
  }

  @override
  String get name => 'version';

  @override
  String get description => 'Print the version.';

  @override
  List<int> get exitCodes => const [0, 64];

  @override
  Future<int> execute() async {
    if (asJson) {
      cli.json({'version': logspyCliVersion});
    } else {
      cli.line('logspy $logspyCliVersion');
    }
    return 0;
  }
}
