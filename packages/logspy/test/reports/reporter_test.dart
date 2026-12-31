import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/remote_settings.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/model/entries.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/remote_harness.dart';
import '../support/memory_store.dart';
import '../transport/fake_channel.dart';

const Map<String, Object?> on = {'errors': true, 'requests': true};

LogSpyRemoteSettings settings(Map<String, Object?> json, [int version = 1]) =>
    LogSpyRemoteSettings.fromJson({'version': version, 'settings': json})!;

final DateTime start = DateTime.utc(2026, 1, 1);

/// A runtime, a fake server and fake time.
class Server {
  Server(
    this.async, {
    LogSpyConfig config = remoteConfig,
    Map<String, Object?>? reports = on,
    MemoryStore? store,
  }) : store = store ?? MemoryStore() {
    runtime = LogSpyRuntime.forTest(
      config,
      activate: true,
      reportStore: this.store,
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/v1/reports/events') {
          if (offline) throw http.ClientException('offline');
          posts.add(jsonDecode(request.body) as Map<String, Object?>);
          return http.Response('{"success":true}', status, headers: headers);
        }
        return http.Response('{"data":{"address":"room-1","name":"n"}}', 200);
      }),
      channelFactory: (_) => FakeChannel(),
    );
    runtime.reporter.now = () => start.add(async.elapsed);
    if (reports != null) runtime.applySettings(settings({'reports': reports}));
    runtime.reporter.load();
    runtime.socket.start('device');
    async.flushMicrotasks();
  }

  final FakeAsync async;
  final MemoryStore store;
  late final LogSpyRuntime runtime;
  final List<Map<String, Object?>> posts = [];
  bool offline = false;
  int status = 200;
  Map<String, String> headers = {};

  List<Map<String, Object?>> get events => [
        for (final post in posts) ...(post['events']! as List).cast<Map<String, Object?>>(),
      ];

  void error(String text, {StackTrace? stack, Object? data}) {
    runtime.emitLog(
      level: LogSpyLevel.error,
      parts: [text, if (data != null) data],
      source: LogSpySource.api,
      stackTrace: stack?.toString(),
    );
    async.flushMicrotasks();
  }

  void request(String url, {int? status, Object? failure, String method = 'post'}) {
    final call = runtime.network.start(
      method: method,
      url: Uri.parse(url),
      source: 'dio',
      headers: const [MapEntry('authorization', 'Bearer HEADERSECRET')],
      body: '{"card":"BODYSECRET"}',
    );
    if (failure != null) {
      call?.fail(failure);
    } else {
      call?.complete(status: status, body: 'ANSWERSECRET');
    }
    async.flushMicrotasks();
  }

  void wait([int seconds = 3]) => async.elapse(Duration(seconds: seconds));
}

void test_(String name, void Function(FakeAsync async) body) => test(name, () {
      fakeAsync((async) {
        body(async);
        LogSpyRuntime.reset();
      });
    });

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(LogSpyRuntime.reset);

  test_('the event has the format of the contract, without bodies or headers', (async) {
    final server = Server(async);
    server.runtime.identify('demo-1042');
    server.runtime.currentRoute = '/checkout';
    server.runtime.emitRoute(
      LogSpyRouteEntry(time: start, operation: 'push', kind: 'page', name: '/checkout'),
    );
    server.runtime.emitLog(level: LogSpyLevel.info, parts: ['paying'], source: LogSpySource.print);
    server.request('https://api.test/orders/5', status: 503);
    server.error('it broke', data: StateError('no'), stack: StackTrace.fromString('#0 pay'));
    expect(server.posts, isEmpty);
    server.wait();

    final post = server.posts.single;
    expect(post['v'], 1);
    expect(post['project'], 'proj');
    expect((post['sdk']! as Map)['name'], 'logspy-flutter');
    expect((post['device']! as Map)['id'], 'room-1');
    expect(post['user'], 'demo-1042');
    final [request, error] = server.events;
    expect(request['kind'], 'request');
    expect(request['route'], '/checkout');
    expect(request['request'], {
      'method': 'POST',
      'url': 'https://api.test/orders/5',
      'status': 503,
      'statusText': 'Service Unavailable',
      'durationMs': isA<int>(),
    });
    expect(error['kind'], 'error');
    expect(error['source'], 'api');
    expect(error['type'], 'StateError');
    expect(error['message'], 'it broke Bad state: no');
    expect(error['stack'], '#0 pay');
    expect(error['count'], 1);
    expect(error['id'], matches(r'^[0-9a-f]{8}-[0-9a-f]{4}-4'));
    expect(
      [for (final c in error['crumbs']! as List) (c as Map)['kind']],
      ['route', 'log', 'request'],
    );
    final sent = jsonEncode(post);
    for (final secret in ['HEADERSECRET', 'BODYSECRET', 'ANSWERSECRET']) {
      expect(sent, isNot(contains(secret)));
    }
    expect(server.store.slots, isEmpty);
  });

  test_('off unless the server switches it on', (async) {
    final server = Server(async, reports: null);
    server.error('one');
    server.request('https://api.test/a', status: 500);
    server.runtime.applySettings(settings({
      'reports': {'errors': false},
    }));
    server.error('two');
    server.wait(600);
    expect(server.posts, isEmpty);
    expect(server.store.writes, 0);
    expect(server.runtime.reporter.waiting, 0);
  });

  test_("Talker's copy of a failed request is not a second report", (async) {
    final server = Server(async);
    for (final tag in ['http-error', 'error']) {
      server.runtime.emitLog(
        level: LogSpyLevel.error,
        parts: ['https://api.test/a $tag'],
        source: LogSpySource.talker,
        tag: tag,
      );
    }
    server.request('https://api.test/a', status: 500);
    server.wait();
    expect([
      for (final e in server.events) e['message']
    ], [
      'https://api.test/a error',
      isNot(contains('http-error')),
    ]);
  });

  test_('each kind has its own switch', (async) {
    final server = Server(async, reports: {'requests': true, 'breadcrumbs': 0});
    server.error('not stored');
    server.request('https://api.test/a', status: 500);
    server.request('https://api.test/b', status: 404);
    server.request('https://api.test/c', status: 200);
    server.wait();
    expect(server.events.single['kind'], 'request');
    expect(server.events.single['crumbs'], isEmpty);
  });

  test_('an app that forbids reports sends nothing', (async) {
    final server = Server(async, config: remoteConfig.copyWith(allowReports: false));
    server.error('boom');
    server.wait(600);
    expect(server.posts, isEmpty);
    expect(server.runtime.reporter.waiting, 0);
  });

  test_('nothing while paused or not tracked', (async) {
    final server = Server(async);
    server.runtime.paused = true;
    server.error('a');
    server.runtime.paused = false;
    server.runtime.setTracking(false);
    server.error('b');
    server.wait();
    expect(server.posts, isEmpty);
  });

  test_('no answer is reported, a cancel is not, nor the server of LOGSPY', (async) {
    final server = Server(async);
    server.request('https://api.test/a', failure: 'Connection refused');
    server.request('https://api.test/b', failure: 'The request was manually cancelled');
    server.request('https://api.test/c', failure: 'Sent again by another interceptor');
    server.request('http://srv:1/api/v1/log/upload', status: 500);
    server.wait();
    expect((server.events.single['request']! as Map)['status'], 0);
    expect(server.events.single['type'], 'NoAnswer');
  });

  test_('privacy rules hide secrets, also those that come after the error', (async) {
    final server = Server(async);
    server.offline = true;
    server.runtime.currentRoute = '/u?pin=4321';
    server.runtime.emitLog(
      level: LogSpyLevel.log,
      parts: ['crumb pin=4321'],
      source: LogSpySource.print,
    );
    server.error('mail pin=4321', stack: StackTrace.fromString('#0 f pin=4321'));
    server.request('https://api.test/a?pin=4321', status: 500);
    server.wait();
    expect(server.store.slots['reports'], contains('4321'));

    server.runtime.applySettings(settings({
      'reports': on,
      'privacy': {
        'keys': ['pin'],
      },
    }, 2));
    async.flushMicrotasks();
    expect(server.store.slots['reports'], isNot(contains('4321')));
    server.offline = false;
    server.wait(30);
    expect(server.events, hasLength(2));
    expect(jsonEncode(server.posts), isNot(contains('4321')));
  });

  test_('repeats within ten seconds are counted, not sent one by one', (async) {
    final server = Server(async);
    server.error('same');
    server.error('same');
    server.error('same');
    server.wait();
    expect(server.events.single['count'], 3);
    server.error('same');
    server.error('same');
    server.wait();
    expect(server.events, hasLength(1));
    server.wait(10);
    expect(server.events, hasLength(2));
    expect(server.events.last['count'], 2);
  });

  test_('at most 100 events an hour, 30 of them kept for crashes', (async) {
    final server = Server(async);
    for (var i = 0; i < 130; i++) {
      server.error('error $i');
      server.wait(3);
    }
    // Logged errors stop at 70.
    expect(server.events, hasLength(70));
    // The crash that comes after the flood is still reported, up to the 100.
    for (var i = 0; i < 40; i++) {
      server.runtime.emitLog(
        level: LogSpyLevel.error,
        parts: [StateError('crash $i')],
        source: LogSpySource.uncaughtError,
        stackTrace: '#0 crash$i (package:app/a.dart:1:1)',
      );
      server.async.flushMicrotasks();
      server.wait(3);
    }
    expect(server.events, hasLength(100));
    expect(server.events.last['message'], contains('crash 29'));
    server.wait(3600);
    server.error('later');
    server.wait();
    expect(server.events, hasLength(101));
  });

  test_('what could not be sent is kept and sent at the next start', (async) {
    final store = MemoryStore();
    final first = Server(async, store: store);
    first.offline = true;
    for (var i = 0; i < 30; i++) {
      first.error('lost $i');
    }
    first.wait();
    expect((jsonDecode(store.slots['reports']!) as Map)['items'], hasLength(20));
    LogSpyRuntime.reset();

    final second = Server(async, store: store);
    second.wait();
    expect(second.events, hasLength(20));
    expect(second.events.last['message'], 'lost 29');
    expect(store.slots, isEmpty);
  });

  test_('429 and 5xx wait longer each time', (async) {
    final server = Server(async)..status = 500;
    server.error('a');
    server.wait(2);
    expect(server.posts, hasLength(1));
    server.wait(4);
    expect(server.posts, hasLength(1));
    server.wait(1);
    expect(server.posts, hasLength(2));
    server.wait(9);
    expect(server.posts, hasLength(2));
    server.wait(1);
    expect(server.posts, hasLength(3));
    server
      ..status = 429
      ..headers = {'retry-after': '120'};
    server.wait(20);
    expect(server.posts, hasLength(4));
    server.wait(119);
    expect(server.posts, hasLength(4));
    server.status = 200;
    server.wait(1);
    expect(server.posts, hasLength(5));
    expect(server.runtime.reporter.waiting, 0);
  });

  test_('403 drops the queue until the settings change', (async) {
    final server = Server(async)..status = 403;
    server.error('a');
    server.wait();
    expect(server.runtime.reporter.waiting, 0);
    expect(server.store.slots, isEmpty);
    server.error('b');
    server.wait(600);
    expect(server.posts, hasLength(1));
    server.status = 200;
    server.runtime.applySettings(settings({'reports': on}, 2));
    server.error('c');
    server.wait();
    expect(server.events.last['message'], 'c');
  });

  test_('a draft can switch reports off but never on', (async) {
    final server = Server(async, reports: {'errors': true});
    server.runtime.tryDraft(settings({'reports': on}));
    server.request('https://api.test/a', status: 500);
    server.wait();
    expect(server.posts, isEmpty);
    server.runtime.tryDraft(settings({
      'reports': {'errors': false},
    }));
    server.error('a');
    server.wait();
    expect(server.posts, isEmpty);
    server.runtime.stopTrying();
  });

  test_('a failing store or server never reaches the app', (async) {
    final server = Server(async, store: MemoryStore()..failWrites = true)..offline = true;
    server.error('a');
    server.wait(600);
    server.runtime.reporter.background();
    async.flushMicrotasks();
    expect(server.runtime.reporter.waiting, 1);
  });

  test('unknown groups and bad values are harmless', () {
    final parsed = settings({
      'reports': {'errors': 'yes', 'breadcrumbs': 51},
      'somethingNew': {'x': 1},
      'ui': {'title': 'T'},
    });
    expect(parsed.ui.title, 'T');
    expect(parsed.reports.isEmpty, isTrue);
    expect(parsed.ignored, contains('somethingNew'));
    final kept = settings({
      'reports': {'errors': true, 'requests': false, 'breadcrumbs': 5},
    });
    expect(LogSpyRemoteSettings.fromJson(kept.toJson())!.sameAs(kept), isTrue);
  });
}
