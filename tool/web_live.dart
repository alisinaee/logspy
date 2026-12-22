// Runs the web live test: serves a built web_live_app.dart, opens it in
// headless Chrome, joins its room as the panel and checks what arrives.
//
//   cd example
//   flutter build web [--wasm] -t integration_test/web_live_app.dart \
//     --dart-define=LOGSPY_ENABLED=true --dart-define=LOGSPY_SERVER=localhost:6752 \
//     --dart-define=LOGSPY_PROJECT=logspy-web-live
//   cd ..
//   dart run tool/web_live.dart --server localhost:6752 [--wasm]
//
// To check two builds at once, give each its own LOGSPY_PROJECT and pass it
// with --project; --site says where the build is.
// --chrome=<flag> passes a flag on to Chrome. Chrome comes from CHROME_EXECUTABLE or its usual place. Pure Dart.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

Future<void> main(List<String> args) async {
  String option(String name, String fallback) {
    final i = args.indexOf(name);
    return i >= 0 && i + 1 < args.length ? args[i + 1] : fallback;
  }

  final server = option('--server', 'localhost:6752');
  final site = Directory(option('--site', 'example/build/web'));
  final project = option('--project', 'logspy-web-live');
  final wasm = args.contains('--wasm');

  final before = await _rooms(server, project);
  final web = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  web.listen((request) => unawaited(_serve(site, request)));
  final profile = Directory.systemTemp.createTempSync('logspy-web-live');
  final chrome = await Process.start(_chrome(), [
    '--headless=new',
    '--user-data-dir=${profile.path}',
    '--no-first-run',
    '--no-default-browser-check',
    if (Platform.environment['CI'] != null) '--no-sandbox',
    // Flutter runs the WASM build only where WebGL works, and a CI runner has
    // no GPU: without software WebGL it would silently run the JS build.
    '--enable-unsafe-swiftshader',
    '--enable-logging=stderr',
    ...args.where((a) => a.startsWith('--chrome=')).map((a) => a.substring(9)),
    'http://localhost:${web.port}/',
  ]);
  unawaited(chrome.stdout.drain<void>());
  final browserLog = <String>[];
  chrome.stderr
      .transform(const Utf8Decoder(allowMalformed: true))
      .transform(const LineSplitter())
      .listen(browserLog.add);

  var failed = true;
  try {
    failed = !await _check(server, project, before, wasm: wasm);
  } catch (error) {
    stderr
      ..writeln('✗ $error')
      ..writeln('The end of the Chrome log:')
      ..writeAll(browserLog.skip(max(0, browserLog.length - 40)), '\n')
      ..writeln();
  } finally {
    chrome.kill();
    await chrome.exitCode;
    await web.close(force: true);
    try {
      profile.deleteSync(recursive: true);
    } catch (_) {}
  }
  exit(failed ? 1 : 0);
}

Future<bool> _check(
  String server,
  String project,
  Set<String> before, {
  required bool wasm,
}) async {
  final address = await _until('the device joined a room', () async {
    final fresh = (await _rooms(server, project)).difference(before);
    return fresh.isEmpty ? null : fresh.first;
  });
  final panel = await _Panel.join(server, address);
  await _until('the app finished', () => panel.text.contains('web live done') ? true : null);
  await _until('three finished requests', () => panel.finished.length >= 3 ? true : null);
  await _until('the async error', () => panel.text.contains('web async error') ? true : null);
  await _until('the route', () => panel.text.contains('/web-details') ? true : null);

  int count(String text) => text.allMatches(panel.text).length;
  Map<String, Object?>? request(String end) =>
      panel.finished.where((r) => '${r['url']}'.endsWith(end)).firstOrNull;
  final auth = (request('/posts')?['requestHeader'] as List? ?? const [])
      .whereType<List<Object?>>()
      .where((h) => '${h.first}'.toLowerCase() == 'authorization');

  final checks = <String, bool>{
    'the SDK says it is logspy': panel.clientInfo?['sdk'] == 'logspy',
    'print once': count('web print line') == 1,
    'debugPrint once': count('web debugPrint line') == 1,
    'Talker once': count('web Talker line') == 1,
    'Flutter error': count('web Flutter error') >= 1,
    'uncaught async error': count('web async error') >= 1,
    'built as ${wasm ? 'WASM' : 'JS'}': panel.raw.contains(RegExp('wasm.{0,80}$wasm')),
    'Dio GET 200, once':
        panel.finished.where((r) => '${r['url']}'.endsWith('/todos/1')).length == 1 &&
            request('/todos/1')?['status'] == 200,
    'Dio 404': request('/does-not-exist')?['status'] == 404,
    'http POST 201': request('/posts')?['status'] == 201,
    'Authorization redacted': auth.isNotEmpty && auth.first.last == '<redacted>',
    'the secret never left the page': !panel.raw.contains('web-live-secret'),
  };
  checks.forEach((name, ok) => stdout.writeln('${ok ? '✓' : '✗'} $name'));
  await panel.close();
  return !checks.containsValue(false);
}

Future<T> _until<T>(String what, FutureOr<T?> Function() probe) async {
  final end = DateTime.now().add(const Duration(seconds: 45));
  while (DateTime.now().isBefore(end)) {
    final value = await probe();
    if (value != null) return value;
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  throw TimeoutException('Waited 45 s for: $what');
}

Future<Set<String>> _rooms(String server, String project) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(
      Uri.parse('http://$server/api/v1/room/list?group=$project'),
    );
    final body = jsonDecode(await utf8.decodeStream(await request.close())) as Map;
    return {
      for (final room in (body['data'] as List? ?? const []).cast<Map<String, Object?>>())
        if ('${room['group']}' == project) '${room['address']}',
    };
  } finally {
    client.close();
  }
}

Future<void> _serve(Directory site, HttpRequest request) async {
  const types = {
    'html': 'text/html',
    'js': 'text/javascript',
    'mjs': 'text/javascript',
    'json': 'application/json',
    'wasm': 'application/wasm',
    'png': 'image/png',
  };
  final path = request.uri.path == '/' ? '/index.html' : request.uri.path;
  final file = File('${site.path}$path');
  final response = request.response;
  // WASM with skwasm wants a cross-origin isolated page.
  response.headers
    ..set('Cross-Origin-Opener-Policy', 'same-origin')
    ..set('Cross-Origin-Embedder-Policy', 'credentialless');
  if (path.contains('..') || !file.existsSync()) {
    response.statusCode = HttpStatus.notFound;
  } else {
    response.headers.contentType = ContentType.parse(
      types[path.split('.').last] ?? 'application/octet-stream',
    );
    await response.addStream(file.openRead());
  }
  await response.close();
}

String _chrome() {
  final set = Platform.environment['CHROME_EXECUTABLE'];
  if (set != null && set.isNotEmpty) return set;
  if (Platform.isMacOS) return '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
  if (Platform.isWindows) return r'C:\Program Files\Google\Chrome\Application\chrome.exe';
  return 'google-chrome';
}

class _Panel {
  _Panel(this._socket);

  final WebSocket _socket;
  final Map<String, Map<String, Object?>> _console = {};
  final Map<String, Map<String, Object?>> _network = {};
  final StringBuffer _raw = StringBuffer();
  Map<String, Object?>? clientInfo;
  Object? _self;

  String get raw => _raw.toString();

  String get text => _console.values
      .expand((c) => (c['logs'] as List? ?? const []).whereType<Map<String, Object?>>())
      .map((atom) => '${atom['value']}')
      .join('\n');

  List<Map<String, Object?>> get finished =>
      _network.values.where((r) => r['readyState'] == 4).toList();

  static Future<_Panel> join(String server, String address) async {
    // Closed by close().
    // ignore: close_sinks
    final socket = await WebSocket.connect(
      'ws://$server/api/v1/ws/room/join?address=$address&name=web-live&userId=Debugger&forceCreate=false',
    );
    final panel = _Panel(socket);
    socket.listen(panel._onFrame);
    return panel;
  }

  void _onFrame(Object? data) {
    _raw.writeln(data);
    final frame = jsonDecode('$data') as Map<String, Object?>;
    final content = frame['content'];
    if (content is! Map) return;
    if (frame['type'] == 'connect') {
      _self = content['selfConnection'];
      for (final peer in (content['roomConnections'] as List).whereType<Map<String, Object?>>()) {
        if (peer['userId'] == 'Client') _askForHistory(peer);
      }
      return;
    }
    // The room exists before the app has joined it, so the app can come second.
    if (frame['type'] == 'join') {
      final peer = content['connection'];
      if (peer is Map && peer['userId'] == 'Client') _askForHistory(peer);
      return;
    }
    final message = content['data'];
    if (message is! Map || message['data'] is! Map) return;
    final payload = (message['data'] as Map).cast<String, Object?>();
    switch (message['type']) {
      case 'console':
        _console['${payload['id']}'] = payload;
      case 'network':
        _network['${payload['id']}'] = payload;
      case 'client-info':
        clientInfo = payload;
    }
  }

  void _askForHistory(Object? client) => _socket.add(
        jsonEncode({
          'type': 'message',
          'content': {
            'data': {
              'type': 'debugger-online',
              'data': {'latestId': ''},
            },
            'from': _self,
            'to': client,
          },
        }),
      );

  Future<void> close() => _socket.close();
}
