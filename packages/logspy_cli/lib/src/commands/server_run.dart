import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:logspy_mcp/client.dart';

import '../base.dart';

/// Where the server programs are published.
const serverReleases =
    'https://api.github.com/repos/alisinaee/logspy/releases?per_page=100';
const _releasesPage = 'https://github.com/alisinaee/logspy/releases';
const _defaultPort = 6752;

/// A server program that can be downloaded.
class ServerDownload {
  ServerDownload(this.version, this.program, this.sums);

  final String version;
  final Uri program;

  /// The file with the SHA-256 of every program of this release.
  final Uri sums;

  /// The newest `server-v*` release in [releases], GitHub's own list, that has
  /// the program [asset] and its checksums.
  static ServerDownload? newest(Object? releases, String asset) {
    if (releases is! List) return null;
    for (final release in releases.whereType<Map<String, Object?>>()) {
      final tag = release['tag_name'];
      if (tag is! String || !tag.startsWith('server-v')) continue;
      if (release['draft'] == true || release['prerelease'] == true) continue;
      Uri? url(String name) {
        for (final a in (release['assets'] as List? ?? const [])) {
          if (a is Map && a['name'] == name) {
            return Uri.tryParse('${a['browser_download_url']}');
          }
        }
        return null;
      }

      final program = url(asset), sums = url('SHA256SUMS.txt');
      if (program == null || sums == null) continue;
      return ServerDownload(tag.substring('server-v'.length), program, sums);
    }
    return null;
  }
}

/// The addresses a phone on the same network may reach, best guess first.
/// Link-local, VPN and test ranges are left out.
List<String> reachable(List<String> addresses) {
  bool private(String a) {
    final p = a.split('.').map(int.tryParse).toList();
    if (p.length != 4 || p.contains(null)) return false;
    return p[0] == 10 ||
        (p[0] == 192 && p[1] == 168) ||
        (p[0] == 172 && p[1]! >= 16 && p[1]! <= 31);
  }

  return [
    for (final start in ['192.168.', '10.', '172.'])
      ...addresses.where((a) => a.startsWith(start) && private(a)),
  ];
}

/// `logspy server run`: the server as a plain program, without docker.
class ServerRunCommand extends LogspyCommand {
  ServerRunCommand(super.cli) {
    argParser
      ..addOption(
        'port',
        abbr: 'p',
        help: 'Port of the panel. Remembered for the next run.',
      )
      ..addFlag(
        'update',
        negatable: false,
        help: 'Get the newest server first.',
      )
      ..addOption(
        'program',
        help: 'Run this server program instead of downloading one.',
      )
      ..addFlag(
        'verbose',
        negatable: false,
        help: 'Also show what the server logs.',
      )
      ..addFlag(
        'dry-run',
        negatable: false,
        help: 'Only print what would be downloaded and run.',
      );
  }

  @override
  String get name => 'run';

  @override
  String get description =>
      'Run the LOGSPY server here, without docker. Downloads it once.';

  @override
  List<int> get exitCodes => const [0, 1, 2, 64];

  Directory get _folder {
    final config = cli.configFile;
    if (config == null) {
      throw LogspyException('No home folder to keep the server in.');
    }
    return Directory('${config.parent.path}/server');
  }

  String get _asset =>
      'logspy-server-${cli.io.platform}${cli.io.isWindows ? '.exe' : ''}';

  @override
  Future<int> execute() async {
    final folder = _folder;
    final given = option('program');
    if (given != null && flag('update')) {
      usageException('--update downloads a server, --program names your own.');
    }
    final port = _port(folder);
    final installed = _installed(folder);
    if (flag('dry-run')) {
      if (given == null && (installed == null || flag('update'))) {
        cli.line('download $_asset from $_releasesPage');
      }
      cli.line(
        'run ${given ?? installed?.path ?? '${folder.path}/$_asset'} '
        'in ${folder.path} on port $port',
      );
      return 0;
    }

    // Before the download: a taken port would waste it.
    if (!await cli.io.portIsFree(port)) {
      cli.note(
        'Port $port is in use. If that is LOGSPY, open http://localhost:$port . '
        'If not, choose another port: logspy server run --port ${port + 1}',
      );
      return 2;
    }

    final File program;
    if (given != null) {
      program = File(given).absolute;
      if (!program.existsSync()) usageException('No file at $given.');
    } else if (installed != null && !flag('update')) {
      program = installed;
    } else {
      program = await _download(folder, installed);
    }
    await _createFolder(folder);
    _savePort(folder, port);

    final addresses = reachable(await cli.io.addresses());
    final host = addresses.isEmpty ? '<this computer>' : addresses.first;
    cli
      ..line('Panel        http://localhost:$port')
      ..line(
        'Your app     flutter run --dart-define=LOGSPY_ENABLED=true '
        '--dart-define=LOGSPY_SERVER=$host:$port',
      );
    if (addresses.length > 1) {
      cli.line(
        'Or, if the phone cannot reach it: ${addresses.skip(1).join(', ')}',
      );
    }
    cli
      ..line('Data         ${folder.path}')
      ..line('Stop         Ctrl+C');
    if (!_hasPassword(folder)) {
      cli.note(
        'Anyone on your network can open the panel. Set AUTH_PASSWORD to ask '
        'for a password.',
      );
    }

    var stopped = false;
    final stop = cli.io.interrupted().then((_) => stopped = true);
    final int code;
    try {
      code = await cli.io.exec(
        [program.path],
        workingDirectory: folder.path,
        output: _ServerOutput(cli, all: flag('verbose')),
        stop: stop,
      );
    } on ProcessException catch (e) {
      throw LogspyException('The server did not start: ${e.message}');
    }
    if (stopped) return 0;
    cli.note('The server ended (exit code $code). See more with --verbose.');
    return 1;
  }

  /// The newest program that was downloaded before.
  File? _installed(Directory folder) {
    final file = File('${folder.path}/$_asset');
    return file.existsSync() ? file : null;
  }

  Future<File> _download(Directory folder, File? installed) async {
    Object? list;
    try {
      list = jsonDecode(
        utf8.decode(await cli.io.download(Uri.parse(serverReleases))),
      );
    } on Exception catch (e) {
      throw LogspyException(
        'Could not ask GitHub for the newest server: $e\n'
        'Download one from $_releasesPage and pass it with --program.',
      );
    }
    final found = ServerDownload.newest(list, _asset);
    if (found == null) {
      throw LogspyException(
        'There is no server program for ${cli.io.platform} yet. Use docker: '
        'logspy server start',
      );
    }
    cli.note(
      'Downloading LOGSPY server ${found.version} from ${found.program}',
    );
    final List<int> bytes;
    final String sums;
    try {
      sums = utf8.decode(await cli.io.download(found.sums));
      bytes = await cli.io.download(found.program);
    } on Exception catch (e) {
      throw LogspyException('The download failed: $e');
    }
    final wanted = [
      for (final line in const LineSplitter().convert(sums))
        if (line.trim().split(RegExp(r'\s+\*?')) case [
          final sum,
          final name,
        ] when name == _asset)
          sum.toLowerCase(),
    ];
    if (wanted.length != 1 || wanted.single != '${sha256.convert(bytes)}') {
      throw LogspyException(
        'The download does not match its checksum, so it was not used. '
        'Try again.',
      );
    }
    // Moved into place when complete, so a broken write is never run.
    await _createFolder(folder);
    final part = File('${folder.path}/$_asset.part')..writeAsBytesSync(bytes);
    await _onlyMine(part.path);
    if (installed != null) installed.deleteSync();
    return part.renameSync('${folder.path}/$_asset');
  }

  Future<void> _createFolder(Directory folder) async {
    if (folder.existsSync()) return;
    folder.createSync(recursive: true);
    // It holds the logs of your apps, and the password if you set one.
    await _onlyMine(folder.path);
  }

  Future<void> _onlyMine(String path) async {
    if (cli.io.isWindows) return;
    if (await cli.io.exec(['chmod', '700', path]) != 0) {
      throw LogspyException('Could not set the permissions of $path.');
    }
  }

  File _config(Directory folder) => File('${folder.path}/config.json');

  /// The server's own settings, kept next to its data.
  Map<String, Object?> _readConfig(Directory folder) {
    final file = _config(folder);
    if (!file.existsSync()) return {};
    try {
      final json = jsonDecode(file.readAsStringSync());
      if (json is Map<String, Object?>) return json;
    } on FormatException {
      // Reported below.
    }
    throw LogspyException('${file.path} is not valid JSON. Fix or delete it.');
  }

  int _port(Directory folder) {
    final text = option('port') ?? _readConfig(folder)['port']?.toString();
    if (text == null) return _defaultPort;
    final port = int.tryParse(text);
    if (port == null || port < 1 || port > 65535) {
      usageException('Not a port: $text.');
    }
    return port;
  }

  void _savePort(Directory folder, int port) {
    final config = _readConfig(folder);
    if (config['port'] == '$port') return;
    _config(folder).writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert({...config, 'port': '$port'})}\n',
    );
  }

  bool _hasPassword(Directory folder) {
    if ((cli.io.env['AUTH_PASSWORD'] ?? '').isNotEmpty) return true;
    final auth = _readConfig(folder)['authConfig'];
    return auth is Map && '${auth['password'] ?? ''}'.isNotEmpty;
  }
}

/// The server logs every request. Only its problems are shown, unless [all].
class _ServerOutput implements StringSink {
  _ServerOutput(this.cli, {required this.all});

  final Cli cli;
  final bool all;

  @override
  void writeln([Object? object = '']) {
    final line = '$object';
    if (all || !line.contains('level=info')) cli.note(line);
  }

  @override
  void write(Object? object) => writeln(object);

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) =>
      writeln(objects.join(separator));

  @override
  void writeCharCode(int charCode) => writeln(String.fromCharCode(charCode));
}
