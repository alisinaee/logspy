/// The LOGSPY Lab against the running SDK: every scenario goes through the
/// public capture paths, and what the panel would receive is compared with
/// what the Lab says. The inputs and the Lab's answers are written by
/// `packages/logspy_mcp/test/lab_parity_test.dart`.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:http/testing.dart';
import 'package:logspy/integration.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_server.dart' show until;
import 'transport/fake_channel.dart';

typedef _Json = Map<String, Object?>;

const _golden = '../logspy_mcp/test/lab_parity.json';
const _self = {'address': 'self-1', 'userId': 'Client'};
const _panel = {'address': 'dbg-1', 'userId': 'Debugger'};

/// What the running SDK did with one item of a scenario.
class _Item {
  _Item(this.kind, {this.name});

  final String kind;
  final String? name;
  final List<_Json> frames = [];

  /// The texts the app gave for it.
  String input = '';

  bool get sent => frames.isNotEmpty;

  bool get cut {
    if (kind == 'message') return _text.endsWith('(cut)') || _text.endsWith('over the limit)');
    if (kind != 'request') return false;
    final data = _last;
    final note = RegExp(r'^\(.*over the .*limit\)$');
    return data['requestTruncated'] != null ||
        data['responseTruncated'] != null ||
        data['responseReason'] == 'Exceed maximum limit' ||
        note.hasMatch('${data['postData']}');
  }

  _Json get _last => (frames.last['data']! as Map<Object?, Object?>).cast<String, Object?>();

  // A socket's connect row has no message.
  String get _text => '${(_last['response'] as Map<Object?, Object?>?)?['data'] ?? ''}';

  List<int> get bytes {
    int size(Object? text) => utf8.encode('${text ?? ''}').length;
    return switch (kind) {
      'request' => [size(_last['postData']), size(_last['response'])],
      'message' => _last['response'] == null ? <int>[] : [size(_text)],
      'storage' => [size(_last['value'])],
      'route' => <int>[],
      _ => [
          (_last['logs']! as List)
              .fold(0, (sum, a) => sum + size((a as Map<Object?, Object?>)['value'])),
        ],
    };
  }

  _Json toJson() => {
        'kind': kind,
        if (name != null) 'name': name,
        'sent': sent,
        if (sent) 'cut': cut,
        // The connect of a socket has no body on either side.
        if (sent) 'bytes': kind == 'message' && _last['response'] == null ? <int>[] : bytes,
      };
}

/// The app's backend: answers each request with what the scenario says.
class _Backend {
  _Backend._(this.server) {
    server.listen(_handle);
  }

  static Future<_Backend> start() async =>
      _Backend._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer server;
  _Json answer = const {};

  Future<void> _handle(HttpRequest request) async {
    await request.drain<void>();
    final response = request.response;
    response.headers.removeAll(HttpHeaders.contentTypeHeader);
    (answer['responseHeaders']! as Map<Object?, Object?>)
        .forEach((k, v) => response.headers.set('$k', '$v'));
    final body = utf8.encode(answer['responseBody']! as String);
    response.contentLength = body.length;
    response.add(body);
    await response.close();
  }
}

/// The running SDK with one app config and one set of server settings, the
/// way an app starts it.
class _Device {
  _Device._(this.backend);

  final _Backend backend;
  late final FakeChannel channel;
  late final LogSpyRuntime runtime;
  late final LogSpyNavigatorObserver observer;
  Route<dynamic>? _route;

  /// Whether errors are reported to `FlutterError`, not left uncaught.
  bool flutterErrors = false;
  int _read = 0;

  static Future<_Device> start(
    _Backend backend,
    LogSpyCapture app,
    _Json settings, {
    Map<String, Object> prefs = const {},
    bool panel = true,
  }) async {
    SharedPreferences.setMockInitialValues({...prefs});
    final device = _Device._(backend);
    var connected = false;
    device.runtime = LogSpyRuntime.forTest(
      LogSpyConfig(
        enabled: true,
        server: 'srv:1',
        project: 'proj',
        ssl: false,
        capture: app,
      ),
      activate: true,
      install: true,
      httpClient: MockClient((request) async {
        final body = request.url.path.endsWith('/settings')
            ? {
                'success': true,
                'data': {'version': 1, 'settings': settings},
              }
            : {
                'data': {'address': 'room-1', 'name': 'n'},
              };
        return http.Response(jsonEncode(body), 200);
      }),
      channelFactory: (_) {
        connected = true;
        return device.channel = FakeChannel();
      },
    );
    await until(() => connected && device.runtime.socket.state.value == LogSpyConnection.online);
    device.channel.serverSend({
      'type': 'connect',
      'content': {
        'selfConnection': _self,
        'roomConnections': [_self, if (panel) _panel],
      },
    });
    await _settle();
    device.observer = LogSpy.createNavigatorObserver() as LogSpyNavigatorObserver;
    device._read = device.channel.rawSent.length;
    return device;
  }

  static Future<void> _settle() => Future<void>.delayed(Duration.zero);

  // The messages of one type sent since the last call.
  List<_Json> take([String frameType = 'broadcast']) {
    final raw = channel.rawSent.sublist(_read);
    _read = channel.rawSent.length;
    return [
      for (final text in raw.cast<String>())
        if (jsonDecode(text) case final Map<String, dynamic> frame when frame['type'] == frameType)
          ((frame['content'] as Map<Object?, Object?>)['data'] as Map<Object?, Object?>)
              .cast<String, Object?>(),
    ];
  }

  void ask(String type, Object? data) => channel.serverSend({
        'type': 'message',
        'content': {
          'data': {'type': type, 'data': data},
          'from': _panel,
          'to': _self,
        },
      });

  static _Item _from(Object? input, _Item item) {
    final text = StringBuffer();
    _strings(input, text);
    return item..input = text.toString();
  }

  Future<List<_Item>> run(List<_Json> actions) async {
    final items = <_Item>[];
    for (final action in actions) {
      switch (action['type']) {
        case 'request':
          items.add(_from(action, await _request(action)));
        case 'log':
          items.add(_from(action, await _log(action)));
        case 'error':
          items.add(_from(action, await _error(action)));
        case 'route':
          items.add(_from(action, await _navigate(action)));
        case 'storage':
          break;
        case 'socket':
          items.addAll(await _socket(action));
      }
    }
    final stored = [
      for (final a in actions)
        if (a['type'] == 'storage') a,
    ];
    if (stored.isNotEmpty) {
      final rows = await _storage(stored);
      items.addAll([for (var i = 0; i < rows.length; i++) _from(stored[i], rows[i])]);
    }
    return items;
  }

  Future<_Item> _request(_Json a) async {
    backend.answer = a;
    final io = HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..connectionFactory =
          (_, __, ___) => Socket.startConnect(InternetAddress.loopbackIPv4, backend.server.port);
    final method = a['method']! as String;
    final url = Uri.parse(a['url']! as String);
    final headers = (a['headers']! as Map<Object?, Object?>).cast<String, String>();
    final body = utf8.encode(a['body']! as String);
    if (a['io'] == true) {
      // As `Image.network` does: only the `dart:io` hook can see it.
      final request = await io.openUrl(method, url);
      headers.forEach(request.headers.set);
      request.add(body);
      await (await request.close()).drain<void>();
    } else {
      final client = LogSpyHttpClient(IOClient(io));
      final request = http.Request(method, url)..bodyBytes = body;
      request.headers.addAll(headers);
      await (await client.send(request)).stream.drain<void>();
    }
    io.close(force: true);
    await _settle();
    return _Item('request')..frames.addAll(take().where((m) => m['type'] == 'network'));
  }

  Future<_Item> _log(_Json a) async {
    final source = a['source']! as String;
    final parts = a['parts']! as List;
    final tag = a['tag'] as String?;
    runZoned(
      () {
        switch (source) {
          case 'print':
            print(parts.single); // ignore: avoid_print
          case 'debugPrint':
            debugPrint(parts.single as String);
          case 'talker':
            LogSpyIntegration.log(
              level: LogSpyLevel.log,
              parts: parts,
              tag: tag,
              source: source,
            );
          default:
            LogSpy.log(parts.first, data: parts.length > 1 ? parts[1] : null, tag: tag);
        }
      },
      zoneSpecification: LogSpy.zoneSpecification,
    );
    await _settle();
    return _console();
  }

  _Item _console() => _Item('console')..frames.addAll(take().where((m) => m['type'] == 'console'));

  Future<_Item> _error(_Json a) async {
    final error = _Thrown(a['message']! as String);
    final stack = StackTrace.fromString(a['stack']! as String);
    if (flutterErrors) {
      FlutterError.resetErrorCount();
      // What Flutter itself prints for the error must not be recorded again.
      runZoned(
        () => FlutterError.onError!(
          FlutterErrorDetails(exception: error, stack: stack, library: 'uncaught'),
        ),
        zoneSpecification: LogSpy.zoneSpecification,
      );
    } else {
      PlatformDispatcher.instance.onError?.call(error, stack);
    }
    await _settle();
    final frames = _console().frames;
    expect(frames.length, lessThan(2), reason: 'one line for one error');
    return _Item('error')..frames.addAll(frames);
  }

  Future<_Item> _navigate(_Json a) async {
    final page = MaterialPage<void>(
      key: ValueKey(a['address']! as String),
      name: a['name']! as String,
      child: const SizedBox(),
    );
    final route = PageRouteBuilder<void>(settings: page, pageBuilder: (_, __, ___) => page.child);
    switch (a['operation']) {
      case 'replace':
        observer.didReplace(newRoute: route, oldRoute: _route);
      default:
        observer.didPush(route, _route);
    }
    _route = route;
    await _settle();
    return _Item('route')..frames.addAll(_console().frames);
  }

  Future<List<_Item>> _storage(List<_Json> stored) async {
    take('message');
    ask('refresh', 'AppStorage');
    var replies = <_Json>[];
    for (var i = 0; i < 20 && replies.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      replies = take('message').where((m) => m['type'] == 'storage').toList();
    }
    final rows = replies.isEmpty
        ? <Object?>[]
        : (replies.single['data']! as Map<Object?, Object?>)['data']! as List;
    final values = {for (final row in rows.cast<Map<Object?, Object?>>()) '${row['name']}': row};
    return [
      for (final a in stored)
        _Item('storage', name: a['key']! as String)
          ..frames.addAll([
            if (values[a['key']] case final row?)
              {'type': 'storage', 'data': row.cast<String, Object?>()},
          ]),
    ];
  }

  Future<List<_Item>> _socket(_Json a) async {
    final start = DateTime(2026);
    var clock = start;
    runtime.network.now = () => clock;
    final server = FakeChannel();
    final socket = LogSpyWebSocketChannel(server, url: Uri.parse(a['url']! as String));
    final got = socket.stream.listen((_) {});
    await socket.ready;
    await _settle();
    final items = [
      _from(a['url'], _Item('message'))..frames.addAll(take().where((m) => m['type'] == 'network')),
    ];
    for (final message in (a['messages']! as List).cast<List<Object?>>()) {
      final [at as int, sent as bool, data as String] = message;
      clock = start.add(Duration(milliseconds: at));
      sent ? socket.sink.add(data) : server.serverSendRaw(data);
      await _settle();
      final frames = take().where((m) => m['type'] == 'network').toList();
      // A note about skipped messages comes before the message that follows.
      for (final note in frames.take(frames.isEmpty ? 0 : frames.length - 1)) {
        items.add(_Item('message')..frames.add(note));
      }
      items.add(
        _from(data, _Item('message'))
          ..frames.addAll(frames.skip(frames.isEmpty ? 0 : frames.length - 1)),
      );
    }
    // Closing reports what is still to be reported.
    await socket.sink.close();
    await _settle();
    for (final m in take()) {
      if (m['type'] == 'network' && (m['data']! as Map<Object?, Object?>)['response'] != null) {
        items.add(_Item('message')..frames.add(m));
      }
    }
    await got.cancel();
    return items;
  }

  /// What a panel that joins now gets, in place of what was sent live.
  Future<List<_Json>> join() async {
    take('message');
    ask('debugger-online', <String, Object?>{});
    await _settle();
    return take('message');
  }

  /// What a panel sees when it opens the logged objects of [items].
  Future<void> open(List<_Item> items) async {
    for (final item in items) {
      if (item.kind != 'console') continue;
      for (final frame in List.of(item.frames)) {
        final logs = (frame['data']! as Map<Object?, Object?>)['logs']! as List;
        final ids = [
          for (final atom in logs.cast<Map<Object?, Object?>>())
            if (atom['__atomId'] case final String id) id,
        ];
        take('message');
        for (var i = 0; i < ids.length && i < 500; i++) {
          ask('atom-detail', ids[i]);
          await _settle();
          for (final reply in take('message')) {
            item.frames.insert(0, reply);
            for (final atom
                in (reply['data']! as Map<Object?, Object?>).values.cast<Map<Object?, Object?>>()) {
              if (atom['__atomId'] case final String id) ids.add(id);
            }
          }
        }
      }
    }
  }
}

class _Thrown implements Exception {
  _Thrown(this.message);

  final String message;

  @override
  String toString() => message;
}

LogSpyCapture _app(_Json? json) {
  const d = LogSpyCapture();
  final map = json ?? const <String, Object?>{};
  bool flag(String key) => map[key] as bool? ?? true;
  Set<String> names(String key, Set<String> fallback) =>
      (map[key] as List?)?.cast<String>().toSet() ?? fallback;
  const known = {
    'print',
    'debugPrint',
    'errors',
    'network',
    'ioHttpClient',
    'routes',
    'storage',
    'maxBodyBytes',
    'bodyPreviewBytes',
    'urlLimits',
    'ignoreUrls',
    'redactHeaders',
    'redactBodyKeys',
    'redactQueryParams',
  };
  expect(known.containsAll(map.keys), isTrue, reason: 'unknown app limit in $map');
  return LogSpyCapture(
    print: flag('print'),
    debugPrint: flag('debugPrint'),
    errors: flag('errors'),
    network: flag('network'),
    ioHttpClient: flag('ioHttpClient'),
    routes: flag('routes'),
    storage: flag('storage'),
    ignoreUrls: names('ignoreUrls', const {}).toList(),
    redactHeaders: names('redactHeaders', d.redactHeaders),
    redactBodyKeys: names('redactBodyKeys', d.redactBodyKeys),
    redactQueryParams: names('redactQueryParams', d.redactQueryParams),
    maxBodyBytes: map['maxBodyBytes'] as int? ?? d.maxBodyBytes,
    bodyPreviewBytes: map['bodyPreviewBytes'] as int? ?? d.bodyPreviewBytes,
    urlLimits: (map['urlLimits'] as Map<Object?, Object?>?)?.cast<String, int>() ?? const {},
  );
}

// The same app and server with nothing hidden, to tell a hidden secret from
// one that never leaves the device.
LogSpyCapture _bare(LogSpyCapture c) => LogSpyCapture(
      print: c.print,
      debugPrint: c.debugPrint,
      errors: c.errors,
      network: c.network,
      ioHttpClient: c.ioHttpClient,
      routes: c.routes,
      storage: c.storage,
      ignoreUrls: c.ignoreUrls,
      maxBodyBytes: c.maxBodyBytes,
      bodyPreviewBytes: c.bodyPreviewBytes,
      urlLimits: c.urlLimits,
      redactHeaders: const {},
      redactBodyKeys: const {},
      redactQueryParams: const {},
      redactPatterns: const {},
    );

_Json _bareSettings(_Json settings) => {
      ...settings,
      if (settings['privacy'] case final Map<Object?, Object?> privacy)
        'privacy': {
          for (final e in privacy.entries)
            if (!const {'headers', 'keys', 'patterns'}.contains(e.key)) '${e.key}': e.value,
        },
    };

// Ids and clocks are random digits, in which a short code could show up.
const _noise = {'id', '__atomId', 'time', 'timestamp', 'startTime', 'endTime', 'costTime'};

void _strings(Object? value, StringBuffer out) {
  if (value is Map) {
    for (final e in value.entries) {
      if (!_noise.contains(e.key)) _strings(e.value, out);
    }
  } else if (value is List) {
    for (final item in value) {
      _strings(item, out);
    }
  } else if (value is String) {
    out.writeln(value);
  }
}

typedef _Run = ({List<_Item> items, String wire});

Future<_Run> _run(
  _Backend backend,
  _Json scenario,
  LogSpyCapture app,
  _Json settings, {
  bool flutterErrors = false,
}) async {
  final actions = (scenario['actions']! as List).cast<_Json>();
  final away = scenario['away']! as bool;
  final device = await _Device.start(
    backend,
    app,
    settings,
    panel: !away,
    prefs: {
      for (final a in actions)
        if (a['type'] == 'storage') a['key']! as String: a['value']! as String,
    },
  );
  try {
    device.flutterErrors = flutterErrors;
    final items = await device.run(actions);
    // Nothing arrives that no action of the scenario made.
    expect(
      [
        for (final m in device.take())
          if (m['type'] != 'client-info') m,
      ],
      isEmpty,
    );
    if (away) {
      final kept = <String>{
        for (final m in await device.join())
          if (m['data'] case {'id': final String id} && final data)
            if (m['type'] != 'network' || data['readyState'] == 4) id,
      };
      for (final item in items) {
        item.frames.retainWhere((f) => kept.contains((f['data']! as Map<Object?, Object?>)['id']));
      }
    } else {
      await device.open(items);
    }
    final wire = StringBuffer();
    for (final item in items) {
      for (final frame in item.frames) {
        _strings(frame['data'], wire);
      }
    }
    return (items: items, wire: wire.toString());
  } finally {
    LogSpyRuntime.reset();
  }
}

bool _has(String wire, String secret) => [
      secret,
      Uri.encodeComponent(secret),
      Uri.encodeQueryComponent(secret),
    ].any(wire.contains);

List<Object?> _expand(Object? runs) => [
      for (final run in (runs! as List).cast<List<Object?>>())
        for (var i = 0; i < (run[0]! as int); i++) run[1],
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final golden = jsonDecode(File(_golden).readAsStringSync()) as _Json;
  final scenarios = (golden['scenarios']! as Map<Object?, Object?>).cast<String, _Json>();
  for (final scenario in scenarios.values) {
    var actions = scenario['actions'];
    if (actions is String) {
      actions = jsonDecode(utf8.decode(gzip.decode(base64Decode(actions))));
    }
    Object? body;
    for (final action in (actions! as List).cast<_Json>()) {
      if (action['responseBody'] == true) action['responseBody'] = body;
      final answer = action['responseBody'];
      if (answer is String && answer.length >= 4000) body = answer;
    }
    scenario['actions'] = actions;
  }

  late _Backend backend;
  late DebugPrintCallback printed;
  setUp(() async {
    // The test binding answers every request itself.
    HttpOverrides.global = null;
    printed = debugPrint;
    debugPrint = debugPrintSynchronously;
    backend = await _Backend.start();
  });
  tearDown(() async {
    LogSpyRuntime.reset();
    debugPrint = printed;
    await backend.server.close(force: true);
  });

  // What the app prints is not wanted in the test's output.
  Future<T> quietly<T>(Future<T> Function() body) => runZoned(
        body,
        zoneSpecification: ZoneSpecification(print: (_, __, ___, ____) {}),
      );

  for (final c in (golden['cases']! as List).cast<_Json>()) {
    final results = (c['results']! as Map<Object?, Object?>).cast<String, _Json>();
    for (final MapEntry(key: id, value: expected) in results.entries) {
      final limits = c['app'] as _Json?;
      final settings = c['settings']! as _Json;
      final scenario = scenarios[id]!;
      // With capture.errors off, Flutter's own print of a reported error is
      // console output, which follows the console switches. The Lab only notes
      // it, so here it must be off too.
      final capture = settings['capture'] as Map<Object?, Object?>?;
      final off = (capture?['errors'] == false || limits?['errors'] == false) &&
          capture?['debugPrint'] != false;
      final hasError =
          (scenario['actions']! as List).cast<_Json>().any((a) => a['type'] == 'error');
      for (final flutter in [false, if (hasError && !off) true]) {
        test('${c['name']}: $id${flutter ? ' through FlutterError' : ''}', () async {
          final app = _app(limits);
          Future<_Run> run(LogSpyCapture capture, _Json server) => quietly(
                () => _run(backend, scenario, capture, server, flutterErrors: flutter),
              );
          final real = await run(app, settings);

          final items = _expand(expected['items']).cast<_Json>();
          final ran = [for (final i in real.items) i.toJson()];
          for (var i = 0; i < items.length && i < ran.length; i++) {
            expect(ran[i], items[i], reason: 'item $i');
          }
          expect(ran.length, items.length, reason: 'number of items');

          _Run? bare;
          final secrets = <String, Object?>{};
          for (final secret in (scenario['secrets']! as List).cast<_Json>()) {
            final value = secret['value']! as String;
            var status = 'visible';
            if (!_has(real.wire, value)) {
              final other = bare ??= await run(_bare(app), _bareSettings(settings));
              // Some rules cannot be turned off, such as the password of a
              // URL: then an item that carries it and arrived whole has hidden
              // it.
              final hidden = _has(other.wire, value) ||
                  real.items.any((i) => i.sent && !i.cut && _has(i.input, value));
              status = hidden ? 'hidden' : 'not sent';
            }
            secrets[secret['id']! as String] = status;
          }
          expect(secrets, expected['secrets']);
        });
      }
    }
  }
}
