import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

import 'server_address.dart';
import 'setup.dart';

const String _usage = '''
Usage: dart run logspy:doctor [options]

Checks the LOGSPY server, WebSocket, CORS, platform files and package version.
''';

Object? _at(Object? json, List<String> keys) {
  var cur = json;
  for (final k in keys) {
    if (cur is Map<String, Object?>) {
      cur = cur[k];
    } else {
      return null;
    }
  }
  return cur;
}

/// Runs `dart run logspy:doctor`. Returns the exit code (0 when every check
/// passes, 1 otherwise).
///
/// [out] receives all output. [projectDir] is the default project folder
/// (`--project-dir` wins). [timeout] is the limit for each network step.
Future<int> runDoctor(
  List<String> args, {
  StringSink? out,
  String? projectDir,
  Map<String, String>? environment,
  Duration timeout = const Duration(seconds: 5),
}) async {
  final sink = out ?? stdout;
  final env = environment ?? Platform.environment;
  final parser = ArgParser()
    ..addOption('server', help: 'LOGSPY server, host:port (or env LOGSPY_SERVER).')
    ..addFlag('ssl', negatable: false, help: 'The server uses https/wss.')
    ..addOption('project-dir', help: 'Flutter app folder. Default: current.')
    ..addOption('origin',
        defaultsTo: 'http://localhost:8080', help: 'Web origin to test CORS with.')
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show this help.');
  final ArgResults res;
  try {
    res = parser.parse(args);
  } on FormatException catch (e) {
    sink
      ..writeln(e.message)
      ..writeln(_usage)
      ..writeln(parser.usage);
    return 64;
  }
  if (res['help'] as bool) {
    sink
      ..writeln(_usage)
      ..writeln(parser.usage);
    return 0;
  }

  final dir = (res['project-dir'] as String?) ?? projectDir ?? Directory.current.path;
  final origin = res['origin'] as String;
  final serverText = (res['server'] as String?) ?? env['LOGSPY_SERVER'];
  final server = ServerAddress.tryParse(serverText);
  final ssl = res['ssl'] as bool || (server?.secure ?? false);

  var failures = 0;
  void pass(String text) => sink.writeln('✓ $text');
  void fail(String text, String fix) {
    failures++;
    sink
      ..writeln('✗ $text')
      ..writeln('  Fix: $fix');
  }

  // 1. Server given
  if (serverText == null || serverText.trim().isEmpty) {
    sink
      ..writeln('! No server address given, so the server was not checked')
      ..writeln('  LOGSPY shows its logs on the device only. To check a server, pass '
          '--server host:port or set LOGSPY_SERVER');
  } else if (server == null) {
    fail(
      'Server address is not valid',
      'pass --server host:port or set LOGSPY_SERVER, for example 192.168.1.4:6752',
    );
  } else {
    pass('Server address: ${server.hostPort}');
    final httpScheme = ssl ? 'https' : 'http';
    final wsScheme = ssl ? 'wss' : 'ws';
    final client = http.Client();
    try {
      // 2. Room list
      if (await _checkList(client, server, httpScheme, timeout)) {
        pass('Server answers at $httpScheme://${server.hostPort}/api/v1/room/list');
      } else {
        fail(
          'Server did not answer /api/v1/room/list with JSON success within '
              '${timeout.inSeconds} s',
          'start the LOGSPY server, check host and port, and use --ssl or '
              'https:// only if the server speaks https',
        );
      }

      // 3. WebSocket
      final ws = await _checkSocket(client, server, httpScheme, wsScheme, timeout);
      if (ws == null) {
        pass('WebSocket connects and the server sends "connect"');
      } else {
        fail('WebSocket check failed: $ws',
            'make sure the server allows WebSocket upgrades on /api/v1/ws and any proxy forwards them');
      }

      // 4. CORS
      final cors = await _checkCors(client, server, httpScheme, origin, timeout);
      if (cors == null) {
        pass('CORS allows $origin');
      } else {
        fail('CORS check failed: $cors',
            'for LOGSPY on web, make the server send Access-Control-Allow-Origin: * (or $origin)');
      }
    } finally {
      client.close();
    }
  }

  // 5. Platform files
  if (Directory(dir).existsSync()) {
    final plan = planSetup(dir, server: server, ssl: ssl);
    if (!plan.hasMissing) {
      pass('Platform files and project setup are in place');
    } else {
      fail('Platform files or project setup are missing:', 'run dart run logspy:setup');
      for (final l in plan.missingLines) {
        sink.writeln('    ${l.printed}');
      }
    }
    for (final l in plan.hintLines) {
      sink.writeln('  ${l.printed}');
    }
  } else {
    fail('Folder not found: $dir', 'run this in your Flutter app folder or pass --project-dir');
  }

  // 6. Version
  final version = _lockedVersion(dir);
  if (version != null) {
    pass('logspy $version is installed');
  } else {
    fail('logspy is not in pubspec.lock', 'run flutter pub add logspy, then flutter pub get');
  }

  sink
    ..writeln('')
    ..writeln(failures == 0
        ? 'All checks passed.'
        : '$failures check${failures == 1 ? '' : 's'} failed.');
  return failures == 0 ? 0 : 1;
}

Future<bool> _checkList(
    http.Client client, ServerAddress server, String scheme, Duration timeout) async {
  try {
    final r = await client.get(server.uri(scheme, '/api/v1/room/list')).timeout(timeout);
    if (r.statusCode != 200) return false;
    return _at(jsonDecode(r.body), ['success']) == true;
  } on Exception {
    return false;
  }
}

/// Returns null on success, else a short reason.
Future<String?> _checkSocket(http.Client client, ServerAddress server, String scheme,
    String wsScheme, Duration timeout) async {
  WebSocketChannel? channel;
  try {
    final create = await client
        .post(
          server.uri(scheme, '/api/v1/room/create', {
            'name': 'logspy-doctor',
            'group': 'logspy-doctor',
            'title': 'doctor',
          }),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({'useSecret': false, 'secret': ''}),
        )
        .timeout(timeout);
    if (create.statusCode != 200) {
      return 'room/create answered ${create.statusCode}';
    }
    final address = _at(jsonDecode(create.body), ['data', 'address']);
    if (address is! String || address.isEmpty) {
      return 'room/create did not return data.address';
    }
    channel = WebSocketChannel.connect(server.uri(wsScheme, '/api/v1/ws/room/join', {
      'address': address,
      'name': 'client:doctor',
      'userId': 'Client',
      'forceCreate': 'true',
    }));
    await channel.ready.timeout(timeout);
    final frame = await channel.stream.firstWhere((data) {
      if (data is! String) return false;
      try {
        return _at(jsonDecode(data), ['type']) == 'connect';
      } on FormatException {
        return false;
      }
    }).timeout(timeout);
    return frame == null ? 'no frame' : null;
  } on TimeoutException {
    return 'no "connect" frame within ${timeout.inSeconds} s';
  } on StateError {
    return 'the socket closed before a "connect" frame';
  } on Exception catch (e) {
    return e.runtimeType.toString();
  } finally {
    unawaited(channel?.sink.close().catchError((Object _) {}) ?? Future<void>.value());
  }
}

/// Returns null on success, else a short reason.
Future<String?> _checkCors(http.Client client, ServerAddress server, String scheme, String origin,
    Duration timeout) async {
  try {
    final req = http.Request('OPTIONS', server.uri(scheme, '/api/v1/room/create'))
      ..headers['origin'] = origin
      ..headers['access-control-request-method'] = 'POST';
    final streamed = await client.send(req).timeout(timeout);
    final r = await http.Response.fromStream(streamed).timeout(timeout);
    final allow = r.headers['access-control-allow-origin'];
    if (allow == '*' || allow == origin) return null;
    return allow == null
        ? 'no Access-Control-Allow-Origin header'
        : 'Access-Control-Allow-Origin is "$allow"';
  } on Exception catch (e) {
    return e.runtimeType.toString();
  }
}

/// The logspy version from the nearest `pubspec.lock` at or above [dir].
String? _lockedVersion(String dir) {
  var d = Directory(dir).absolute;
  for (var i = 0; i < 8; i++) {
    final f = File('${d.path}${Platform.pathSeparator}pubspec.lock');
    if (f.existsSync()) {
      final v = _parseLockVersion(f.readAsStringSync());
      if (v != null) return v;
    }
    final parent = d.parent;
    if (parent.path == d.path) break;
    d = parent;
  }
  return null;
}

String? _parseLockVersion(String text) {
  final lines = text.split(RegExp(r'\r?\n'));
  var inPackages = false;
  var inLogspy = false;
  for (final line in lines) {
    if (!line.startsWith(' ') && line.trim().isNotEmpty) {
      inPackages = line.startsWith('packages:');
      inLogspy = false;
      continue;
    }
    if (!inPackages) continue;
    if (RegExp(r'^  \S').hasMatch(line)) {
      inLogspy = line.trim() == 'logspy:';
      continue;
    }
    if (inLogspy) {
      final m = RegExp(r'^    version:\s*"?([^"\s]+)"?\s*$').firstMatch(line);
      if (m != null) return m.group(1);
    }
  }
  return null;
}
