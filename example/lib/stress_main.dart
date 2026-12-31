// Heavy-load app for LOGSPY. It behaves like a big app on a bad day: log
// floods, hundreds of requests with large bodies, sockets, SSE, uncaught
// errors, route churn, and a long scrolling list, all at once.
//
//   node tool/stress/mock_api.mjs 7001
//   flutter run -t lib/stress_main.dart --profile \
//     --dart-define=LOGSPY_ENABLED=true --dart-define=LOGSPY_SERVER=10.0.2.2:6752 \
//     --dart-define=LOGSPY_PROJECT=stress --dart-define=STRESS_API=10.0.2.2:7001 \
//     --dart-define=STRESS_MINUTES=5 --dart-define=STRESS_LEVEL=3
// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:http/http.dart' as http;
import 'package:logspy/logspy.dart';
import 'package:logspy_dio/logspy_dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

const _api = String.fromEnvironment('STRESS_API', defaultValue: '10.0.2.2:7001');
const _minutes = int.fromEnvironment('STRESS_MINUTES', defaultValue: 5);
const _level = int.fromEnvironment('STRESS_LEVEL', defaultValue: 3);
// Comma list of workers to run (logs,http,dio,errors,routes,sockets,sse,print,mocks,storage). Empty: all.
const _only = String.fromEnvironment('STRESS_ONLY');

final _rng = Random(7);
final _dio = Dio(BaseOptions(baseUrl: 'http://$_api', validateStatus: (_) => true))
  ..interceptors.add(LogSpyDioInterceptor());
final _client = LogSpyHttpClient(http.Client());
final _navKey = GlobalKey<NavigatorState>();

final _stats = <String, int>{};
void _count(String k) => _stats[k] = (_stats[k] ?? 0) + 1;
final _errTypes = <String, int>{};
void _err(String where, Object e) {
  final k = '$where:${e.runtimeType}:${e.toString().split("\n").first}'.replaceAll(
    RegExp(r'\d+'),
    'N',
  );
  final key = k.length > 110 ? k.substring(0, 110) : k;
  _errTypes[key] = (_errTypes[key] ?? 0) + 1;
}

int _frames = 0, _jank = 0, _worstMs = 0;
final _build = <double>[];

void main() => LogSpy.run(() async {
  WidgetsFlutterBinding.ensureInitialized();
  SchedulerBinding.instance.addTimingsCallback((timings) {
    for (final t in timings) {
      _frames++;
      final ms = t.totalSpan.inMilliseconds;
      if (ms > 16) _jank++;
      if (ms > _worstMs) _worstMs = ms;
      if (_build.length < 5000) _build.add(t.buildDuration.inMicroseconds / 1000);
    }
  });
  LogSpy.identify('stress-user-${_rng.nextInt(1000)}', traits: {'plan': 'pro', 'run': 'stress'});
  LogSpy.addAction('Clear fake cache', () async => 'cleared ${_rng.nextInt(9000)} items');
  runApp(const StressApp());
  unawaited(_runScenario());
});

class StressApp extends StatelessWidget {
  const StressApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    navigatorKey: _navKey,
    navigatorObservers: [LogSpy.createNavigatorObserver()],
    builder: LogSpy.overlay,
    theme: ThemeData.dark(useMaterial3: true),
    home: const BigList(),
  );
}

class BigList extends StatefulWidget {
  const BigList({super.key});
  @override
  State<BigList> createState() => _BigListState();
}

class _BigListState extends State<BigList> {
  final _c = ScrollController();
  Timer? _t;
  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(milliseconds: 40), (_) {
      if (!_c.hasClients) return;
      final max = _c.position.maxScrollExtent;
      final next = _c.offset + 40;
      _c.jumpTo(next > max ? 0 : next);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('Stress ${_stats.values.fold(0, (a, b) => a + b)} events')),
    body: ListView.builder(
      controller: _c,
      itemCount: 20000,
      itemBuilder:
          (_, i) => ListTile(
            leading: CircleAvatar(child: Text('${i % 100}')),
            title: Text('Row $i ${'lorem ' * (i % 7)}'),
            subtitle: Text('subtitle ${_rng.nextInt(99999)}'),
            trailing: const Icon(Icons.chevron_right),
          ),
    ),
  );
}

Map<String, dynamic> _bigMap(int depth, int width) => {
  for (var i = 0; i < width; i++)
    'k$i': depth == 0 ? 'v' * (20 + _rng.nextInt(200)) : _bigMap(depth - 1, width),
  'password': 'hunter2',
  'authorization': 'Bearer eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.sig',
  'email': 'someone@example.com',
};

Future<void> _runScenario() async {
  final end = DateTime.now().add(const Duration(minutes: _minutes));
  final started = DateTime.now();
  print('STRESS start minutes=$_minutes level=$_level api=$_api');
  Timer.periodic(const Duration(seconds: 10), (_) => _report(started));

  final all = <String, Future<void> Function(DateTime)>{
    'logs': _logFlood,
    'http': _httpTraffic,
    'dio': _dioTraffic,
    'errors': _errors,
    'routes': _routes,
    'sockets': _sockets,
    'sse': _sse,
    'print': _printSpam,
    'mocks': _mocks,
    'storage': _storage,
  };
  final want = _only.isEmpty ? all.keys.toSet() : _only.split(',').toSet();
  final workers = [
    for (final e in all.entries)
      if (want.contains(e.key)) e.value(end),
  ];
  await Future.wait(workers);
  _report(started, done: true);
  print('STRESS done');
}

void _report(DateTime started, {bool done = false}) {
  final sorted = [..._build]..sort();
  final p95 =
      sorted.isEmpty ? 0 : sorted[(sorted.length * .95).floor().clamp(0, sorted.length - 1)];
  print(
    'STRESS ${done ? "FINAL" : "tick"} t=${DateTime.now().difference(started).inSeconds}s '
    'frames=$_frames jank=$_jank worst=${_worstMs}ms buildP95=${p95.toStringAsFixed(1)}ms stats=${jsonEncode(_stats)} errTypes=${jsonEncode(_errTypes)}',
  );
}

Future<void> _logFlood(DateTime end) async {
  var n = 0;
  while (DateTime.now().isBefore(end)) {
    for (var i = 0; i < 25 * _level; i++) {
      n++;
      final lvl = LogSpyLevel.values[n % LogSpyLevel.values.length];
      LogSpy.log(
        'flood #$n ${'x' * _rng.nextInt(400)}',
        level: lvl,
        data: n % 10 == 0 ? _bigMap(3, 4) : {'n': n, 'user': 'u${n % 50}'},
        tag: 'tag${n % 12}',
      );
      _count('log');
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

Future<void> _printSpam(DateTime end) async {
  while (DateTime.now().isBefore(end)) {
    for (var i = 0; i < 10 * _level; i++) {
      print('print line ${_rng.nextInt(1 << 30)} ${'p' * _rng.nextInt(300)}');
      debugPrint('debugPrint line ${_rng.nextInt(1 << 30)}');
      _count('print');
    }
    await Future<void>.delayed(const Duration(milliseconds: 150));
  }
}

Future<void> _httpTraffic(DateTime end) async {
  final paths = [
    '/items?n=20&size=100',
    '/items?n=200&size=1000',
    '/big?kb=300',
    '/big?kb=2048',
    if (_only == 'http') '/big?kb=4096',
    '/slow?ms=1500',
    '/status/404',
    '/status/500',
    '/status/302',
  ];
  while (DateTime.now().isBefore(end)) {
    final batch = <Future<void>>[];
    for (var i = 0; i < 6 * _level; i++) {
      final path = paths[_rng.nextInt(paths.length)];
      batch.add(() async {
        try {
          final r = await _client.get(
            Uri.parse('http://$_api$path'),
            headers: {'authorization': 'Bearer abc.def.ghi', 'x-trace': '${_rng.nextInt(1 << 20)}'},
          );
          _count('http.${r.statusCode ~/ 100}xx');
        } catch (e) {
          _err('http', e);
          _count('http.error');
        }
      }());
    }
    await Future.wait(batch);
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
}

Future<void> _dioTraffic(DateTime end) async {
  while (DateTime.now().isBefore(end)) {
    final batch = <Future<void>>[];
    for (var i = 0; i < 4 * _level; i++) {
      batch.add(() async {
        try {
          final r = await _dio.post(
            '/echo',
            data: _bigMap(2, 5),
            options: Options(headers: {'x-api-key': 'sk_live_secret${_rng.nextInt(99)}'}),
          );
          _count('dio.${(r.statusCode ?? 0) ~/ 100}xx');
        } catch (e) {
          _err('dio', e);
          _count('dio.error');
        }
      }());
    }
    await Future.wait(batch);
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
}

Future<void> _errors(DateTime end) async {
  var n = 0;
  while (DateTime.now().isBefore(end)) {
    n++;
    final kind = n % 5;
    // Caught and logged with a stack; uncaught async; framework; same bug many times.
    try {
      switch (kind) {
        case 0:
          throw StateError('Cart is empty for user ${n % 40}');
        case 1:
          throw FormatException('Bad price "${_rng.nextInt(999)}"');
        case 2:
          (null as dynamic).foo();
        case 3:
          throw ArgumentError('same bug repeated');
        default:
          throw TimeoutException('request ${_rng.nextInt(9999)} timed out');
      }
    } catch (e, s) {
      LogSpy.log(e, level: LogSpyLevel.error, stackTrace: s);
      _count('error.logged');
    }
    unawaited(
      Future<void>.delayed(Duration.zero, () => throw StateError('uncaught async ${n % 7}')),
    );
    _count('error.uncaught');
    if (n % 25 == 0) {
      FlutterError.reportError(FlutterErrorDetails(exception: Exception('framework error $n')));
      _count('error.flutter');
    }
    await Future<void>.delayed(Duration(milliseconds: 400 ~/ _level));
  }
}

Future<void> _routes(DateTime end) async {
  var n = 0;
  while (DateTime.now().isBefore(end)) {
    final nav = _navKey.currentState;
    if (nav != null) {
      n++;
      unawaited(
        nav.push(
          MaterialPageRoute<void>(
            settings: RouteSettings(name: '/screen/${n % 30}', arguments: {'id': n}),
            builder:
                (_) => Scaffold(
                  appBar: AppBar(title: Text('Screen $n')),
                  body: Center(child: Text('$n')),
                ),
          ),
        ),
      );
      _count('route');
      await Future<void>.delayed(const Duration(milliseconds: 150));
      nav.pop();
    }
    await Future<void>.delayed(const Duration(milliseconds: 600 ~/ _level));
  }
}

Future<void> _sockets(DateTime end) async {
  while (DateTime.now().isBefore(end)) {
    final url = Uri.parse('ws://$_api/ws');
    try {
      final ch = LogSpyWebSocketChannel(WebSocketChannel.connect(url), url: url);
      await ch.ready;
      final sub = ch.stream.listen((_) => _count('ws.in'), onError: (_) {});
      for (var i = 0; i < 100 * _level; i++) {
        ch.sink.add(
          jsonEncode({'seq': i, 'token': 'Bearer aaa.bbb.ccc', 'pad': 'z' * _rng.nextInt(500)}),
        );
        _count('ws.out');
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await sub.cancel();
      await ch.sink.close();
    } catch (e) {
      _err('ws', e);
      _count('ws.error');
    }
    await Future<void>.delayed(const Duration(seconds: 1));
  }
}

Future<void> _sse(DateTime end) async {
  while (DateTime.now().isBefore(end)) {
    try {
      final req = http.Request('GET', Uri.parse('http://$_api/sse?n=40'));
      final res = await _client.send(req);
      await res.stream.drain<void>();
      _count('sse');
    } catch (_) {
      _count('sse.error');
    }
    await Future<void>.delayed(const Duration(seconds: 2));
  }
}

Future<void> _mocks(DateTime end) async {
  var on = false;
  while (DateTime.now().isBefore(end)) {
    on = !on;
    if (on) {
      LogSpy.addMockRule(
        const LogSpyMockRule(
          id: 'm1',
          urlContains: '/status/404',
          statusCode: 200,
          body: '{"mocked":true}',
        ),
      );
    } else {
      LogSpy.removeMockRule('m1');
    }
    _count('mock.toggle');
    if (_rng.nextInt(4) == 0) {
      LogSpy.pause();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      LogSpy.resume();
      _count('pause');
    }
    await Future<void>.delayed(const Duration(seconds: 5));
  }
}

Future<void> _storage(DateTime end) async {
  final prefs = await SharedPreferences.getInstance();
  var n = 0;
  while (DateTime.now().isBefore(end)) {
    n++;
    await prefs.setString('session_token', 'tok_live_${_rng.nextInt(1 << 30)}');
    await prefs.setString('cart_$n', jsonEncode(_bigMap(1, 4)));
    await prefs.setInt('counter', n);
    await prefs.setStringList('recent_${n % 20}', List.generate(20, (i) => 'item $i'));
    if (n % 5 == 0) await prefs.remove('cart_${n - 3}');
    _count('storage');
    await Future<void>.delayed(Duration(milliseconds: 300 ~/ _level));
  }
}
