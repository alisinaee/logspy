@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/cli/doctor.dart';
import 'package:logspy/src/cli/setup.dart';

import 'fixtures.dart';

/// A fake LOGSPY server for the doctor.
class FakeServer {
  FakeServer({
    this.listSuccess = true,
    this.sendConnect = true,
    this.createSucceeds = true,
    this.corsOrigin = '*',
  });

  final bool listSuccess;
  final bool sendConnect;
  final bool createSucceeds;

  /// Value of Access-Control-Allow-Origin on OPTIONS, `__echo__` to echo the
  /// request origin, null to send none.
  final String? corsOrigin;

  late final HttpServer _server;
  final List<String> requests = [];
  Map<String, String>? lastJoinQuery;
  String? lastCreateBody;

  String get hostPort => '127.0.0.1:${_server.port}';

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen(_handle);
  }

  Future<void> stop() => _server.close(force: true);

  Future<void> _handle(HttpRequest req) async {
    requests.add('${req.method} ${req.uri.path}');
    final path = req.uri.path;
    if (path == '/api/v1/ws/room/join' && WebSocketTransformer.isUpgradeRequest(req)) {
      lastJoinQuery = req.uri.queryParameters;
      // ignore: close_sinks
      final ws = await WebSocketTransformer.upgrade(req);
      if (sendConnect) {
        ws.add(jsonEncode({
          'type': 'connect',
          'content': {'user': 'Client'},
        }));
      }
      ws.listen((_) {}, onDone: () {});
      return;
    }
    if (req.method == 'OPTIONS') {
      if (corsOrigin != null) {
        req.response.headers.set('access-control-allow-origin',
            corsOrigin == '__echo__' ? req.headers.value('origin') ?? '' : corsOrigin!);
      }
      req.response.statusCode = 204;
    } else if (path == '/api/v1/room/list' && req.method == 'GET') {
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode({'success': listSuccess, 'data': <Object>[]}));
    } else if (path == '/api/v1/room/create' && req.method == 'POST') {
      lastCreateBody = await utf8.decodeStream(req);
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode(createSucceeds
          ? {
              'success': true,
              'data': {'address': 'abc123'}
            }
          : {'success': false}));
    } else {
      req.response.statusCode = 404;
    }
    await req.response.close();
  }
}

Future<(int, String)> doctor(Directory dir, List<String> args) async {
  final out = StringBuffer();
  final code = await runDoctor(
    args,
    out: out,
    projectDir: dir.path,
    environment: const {},
    timeout: const Duration(milliseconds: 800),
  );
  return (code, out.toString());
}

Future<Directory> readyProject() async {
  final dir = makeProject(withLogspy: true);
  File('${dir.path}/pubspec.lock').writeAsStringSync(lockFile);
  final code = await runSetup(['--yes'],
      out: StringBuffer(), projectDir: dir.path, environment: const {}, hasTerminal: false);
  expect(code, 0);
  return dir;
}

void main() {
  late Directory dir;
  FakeServer? server;
  tearDown(() async {
    await server?.stop();
    server = null;
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('passes when everything is right', () async {
    dir = await readyProject();
    server = FakeServer();
    await server!.start();
    final (code, out) = await doctor(dir, ['--server', server!.hostPort]);
    expect(out, isNot(contains('✗')));
    expect(code, 0);
    expect(out, contains('✓ Server address: ${server!.hostPort}'));
    expect(out, contains('✓ Server answers'));
    expect(out, contains('✓ WebSocket connects'));
    expect(out, contains('✓ CORS allows http://localhost:8080'));
    expect(out, contains('✓ Platform files'));
    expect(out, contains('✓ logspy 1.0.0-beta.1 is installed'));
    // The protocol the spec describes was used.
    expect(
        server!.requests,
        containsAll(<String>[
          'GET /api/v1/room/list',
          'POST /api/v1/room/create',
          'GET /api/v1/ws/room/join',
          'OPTIONS /api/v1/room/create',
        ]));
    expect(jsonDecode(server!.lastCreateBody!), {'useSecret': false, 'secret': ''});
    expect(server!.lastJoinQuery, {
      'address': 'abc123',
      'name': 'client:doctor',
      'userId': 'Client',
      'forceCreate': 'true',
    });
    expect(out, isNot(contains('abc123')));
  });

  test('a missing button and pages are hints, not failures', () async {
    dir = await readyProject();
    File('${dir.path}/lib/main.dart').writeAsStringSync(mainStartOnly);
    server = FakeServer();
    await server!.start();
    final (code, out) = await doctor(dir, ['--server', server!.hostPort]);
    expect(code, 0);
    expect(out, contains('builder: LogSpy.overlay,'));
    expect(out, contains('navigatorObservers: [LogSpy.navigatorObserver],'));
    expect(out, contains('All checks passed.'));
  });

  test('an https:// address is tested over TLS', () async {
    dir = await readyProject();
    server = FakeServer();
    await server!.start();
    // This server has no TLS, so nothing may pass.
    final (code, out) = await doctor(dir, ['--server', 'https://${server!.hostPort}']);
    expect(code, 1);
    expect(out, contains('✗ Server did not answer'));
    expect(out, isNot(contains('✓ WebSocket')));
    expect(server!.requests, isEmpty);
  });

  test('accepts a CORS origin that echoes the request and honours --origin', () async {
    dir = await readyProject();
    server = FakeServer(corsOrigin: '__echo__');
    await server!.start();
    final (code, out) =
        await doctor(dir, ['--server', server!.hostPort, '--origin', 'http://app.test:3000']);
    expect(code, 0);
    expect(out, contains('✓ CORS allows http://app.test:3000'));
  });

  test('without a server address it checks the rest and says so', () async {
    dir = await readyProject();
    final (code, out) = await doctor(dir, []);
    expect(code, 0);
    expect(out, contains('! No server address given, so the server was not checked'));
    expect(out, contains('All checks passed.'));
  });

  test('fails on a bad server address', () async {
    dir = await readyProject();
    final (code, out) = await doctor(dir, ['--server', 'http://']);
    expect(code, 1);
    expect(out, contains('✗ Server address is not valid'));
    expect(out, contains('Fix: pass --server host:port or set LOGSPY_SERVER'));
  });

  test('LOGSPY_SERVER is used', () async {
    dir = await readyProject();
    server = FakeServer();
    await server!.start();
    final out = StringBuffer();
    final code = await runDoctor([],
        out: out,
        projectDir: dir.path,
        environment: {'LOGSPY_SERVER': server!.hostPort},
        timeout: const Duration(seconds: 2));
    expect(code, 0, reason: out.toString());
  });

  test('fails when the server is down', () async {
    dir = await readyProject();
    final probe = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final port = probe.port;
    await probe.close(force: true);
    final (code, out) = await doctor(dir, ['--server', '127.0.0.1:$port']);
    expect(code, 1);
    expect(out, contains('✗ Server did not answer'));
    expect(out, contains('✗ WebSocket check failed'));
    expect(out, contains('✗ CORS check failed'));
  });

  test('fails when room/list is not success', () async {
    dir = await readyProject();
    server = FakeServer(listSuccess: false);
    await server!.start();
    final (code, out) = await doctor(dir, ['--server', server!.hostPort]);
    expect(code, 1);
    expect(out, contains('✗ Server did not answer'));
    expect(out, contains('✓ WebSocket connects'));
  });

  test('fails when no connect frame arrives', () async {
    dir = await readyProject();
    server = FakeServer(sendConnect: false);
    await server!.start();
    final (code, out) = await doctor(dir, ['--server', server!.hostPort]);
    expect(code, 1);
    expect(out, contains('✗ WebSocket check failed: no "connect" frame'));
  });

  test('fails when room/create gives no address', () async {
    dir = await readyProject();
    server = FakeServer(createSucceeds: false);
    await server!.start();
    final (code, out) = await doctor(dir, ['--server', server!.hostPort]);
    expect(code, 1);
    expect(out, contains('did not return data.address'));
  });

  test('fails on missing or wrong CORS headers', () async {
    dir = await readyProject();
    server = FakeServer(corsOrigin: null);
    await server!.start();
    var (code, out) = await doctor(dir, ['--server', server!.hostPort]);
    expect(code, 1);
    expect(out, contains('no Access-Control-Allow-Origin header'));
    await server!.stop();

    server = FakeServer(corsOrigin: 'http://other.example');
    await server!.start();
    (code, out) = await doctor(dir, ['--server', server!.hostPort]);
    expect(code, 1);
    expect(out, contains('Access-Control-Allow-Origin is "http://other.example"'));
  });

  test('lists missing platform files and a missing package', () async {
    dir = makeProject();
    server = FakeServer();
    await server!.start();
    final (code, out) = await doctor(dir, ['--server', server!.hostPort]);
    expect(code, 1);
    expect(out, contains('✗ Platform files or project setup are missing:'));
    expect(out, contains('Fix: run dart run logspy:setup'));
    expect(out, contains('+ android/app/src/main/AndroidManifest.xml: add INTERNET permission'));
    expect(out, contains('✗ logspy is not in pubspec.lock'));
    expect(out, contains('✓ Server answers'));
  });
}
