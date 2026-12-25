import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../transport/fake_channel.dart';
import 'remote_harness.dart';

/// A runtime whose server publishes [published]; counts the settings reads.
class _Server {
  _Server({LogSpyConfig? config}) {
    runtime = LogSpyRuntime.forTest(
      config ?? remoteConfig,
      activate: true,
      httpClient: MockClient((request) async {
        if (request.url.path == '/api/v1/settings') {
          reads++;
          return http.Response(
            jsonEncode({
              'success': true,
              'data': {'version': version, 'settings': published},
            }),
            200,
          );
        }
        return http.Response('{"data":{"address":"room-1","name":"n"}}', 200);
      }),
      channelFactory: (_) => channel = FakeChannel(),
    );
  }

  late final LogSpyRuntime runtime;
  late FakeChannel channel;
  int version = 1;
  Map<String, Object?> published = {};
  int reads = 0;

  void start(FakeAsync async) {
    runtime.socket.start('device');
    async.flushMicrotasks();
    channel.serverSend({
      'type': 'connect',
      'content': {
        'selfConnection': self,
        'roomConnections': [self],
      },
    });
    async.flushMicrotasks();
  }

  void announce(FakeAsync async, [Object? data = const {'version': 2}]) {
    channel.serverSend({
      'type': 'broadcast',
      'createdAt': 1798188230173,
      'requestId': '',
      'content': {
        'data': {'type': 'settings', 'data': data},
        'from': {'address': 'a1.local', 'createdAt': '...', 'userId': '', 'name': ''},
        'includeSelf': false,
      },
    });
    async.flushMicrotasks();
  }

  void command(FakeAsync async, String text) {
    channel.serverSend({
      'type': 'message',
      'content': {
        'data': {'type': 'debug', 'data': text},
        'from': panel,
        'to': self,
      },
    });
    async.flushMicrotasks();
  }

  String get reply {
    final data = (channel.sentOf('message').last['content']! as Map)['data']! as Map;
    return (((data['data']! as Map)['logs']! as List).first as Map)['value']! as String;
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(LogSpyRuntime.reset);

  group('a settings broadcast', () {
    test('reads the settings again, with remote control off too', () {
      fakeAsync((async) {
        final s = _Server(config: remoteConfig.copyWith(remoteControl: false))..start(async);
        expect(s.reads, 1);
        s.version = 2;
        s.announce(async);
        async.elapse(const Duration(seconds: 2));
        expect(s.reads, 2);
        expect(s.runtime.remoteSettings.version, 2);
      });
    });

    test('a flood reads at most once per two seconds', () {
      fakeAsync((async) {
        final s = _Server()..start(async);
        for (var i = 0; i < 200; i++) {
          s.announce(async, i.isEven ? null : 'forged');
          async.elapse(const Duration(milliseconds: 100));
        }
        async.elapse(const Duration(seconds: 10));
        // 20 s of flood and the one at the start.
        expect(s.reads, lessThanOrEqualTo(12));
        expect(s.reads, greaterThanOrEqualTo(5));
      });
    });

    test('its timers stop with LOGSPY', () {
      fakeAsync((async) {
        final t = _Server()..start(async);
        t.announce(async);
        LogSpyRuntime.reset();
        async.elapse(const Duration(seconds: 10));
        expect(t.reads, 1);
        expect(async.pendingTimers, isEmpty);
      });
    });
  });

  group('/settings try', () {
    String draft(Map<String, Object?> json) => '/settings try ${jsonEncode(json)}';

    test('applies on top of the published settings until off', () {
      fakeAsync((async) {
        final s = _Server()
          ..published = {
            'ui': {'title': 'Published', 'showButton': false},
            'capture': {'network': false},
          }
          ..start(async);
        s.command(
          async,
          draft({
            'ui': {'title': 'Draft'},
            'capture': {'network': true, 'print': false},
          }),
        );
        expect(s.runtime.look.title, 'Draft');
        expect(s.runtime.look.showButton, isFalse);
        expect(s.runtime.capture.print, isFalse);
        expect(s.runtime.capture.network, isFalse, reason: 'a draft only restricts');
        expect(s.runtime.roomTags()['settings'], '1+try');

        // A new publish keeps the draft on top.
        s
          ..version = 2
          ..published = {
            'ui': {'title': 'Newer'},
          };
        s.announce(async);
        async.elapse(const Duration(seconds: 3));
        expect(s.runtime.look.title, 'Draft');
        expect(s.runtime.roomTags()['settings'], '2+try');

        s.command(async, '/settings try off');
        expect(s.runtime.look.title, 'Newer');
        expect(s.runtime.capture.print, isTrue);
        expect(s.runtime.roomTags()['settings'], '2');
      });
    });

    test('ends after 60 minutes and is never cached', () {
      fakeAsync((async) {
        final s = _Server()..start(async);
        s.command(
          async,
          draft({
            'ui': {'title': 'Draft'},
          }),
        );
        async.flushMicrotasks();
        String? cached;
        SharedPreferences.getInstance().then((p) => cached = p.getString(
              'logspy.remote_settings.v1',
            ));
        async.flushMicrotasks();
        expect(cached, isNot(contains('Draft')));
        async.elapse(const Duration(minutes: 59));
        expect(s.runtime.trying, isTrue);
        async.elapse(const Duration(minutes: 2));
        expect(s.runtime.trying, isFalse);
        expect(s.runtime.look.title, isNull);
      });
    });

    test('names the keys that are not valid', () {
      fakeAsync((async) {
        final s = _Server()..start(async);
        s.command(
          async,
          draft({
            'ui': {
              'title': 'ok',
              'colour': 1,
              'tabs': ['console', 'nope']
            },
            'strings': {
              'textDirection': 'auto',
              'overrides': {'viewLogs': 'ok', 'viewLog': 'no'},
            },
            'extra': true,
          }),
        );
        expect(s.reply, contains('ui.colour'));
        expect(s.reply, contains('ui.tabs'));
        expect(s.reply, contains('extra'));
        expect(s.reply, isNot(contains('textDirection')));
        expect(s.reply, isNot(contains('ui.title')));
      });
    });

    test('takes up to 32 KB, other commands 4000 characters', () {
      fakeAsync((async) {
        final s = _Server()..start(async);
        final long = draft({
          'capture': {
            'ignoreUrls': [for (var i = 0; i < 40; i++) '/$i/${'x' * 190}'],
          },
        });
        expect(long.length, greaterThan(4000));
        s.command(async, long);
        expect(s.runtime.trying, isTrue);
        s.command(async, '/settings try off');
        s.command(async, '/settings try {"ui":{"title":"${'x' * 33000}"}}');
        expect(s.runtime.trying, isFalse);
        expect(s.reply, contains('32 KB'));
        s.command(async, '/status ${'x' * 5000}');
        expect(s.reply, 'Unknown command. Type /help.');
        for (final bad in ['{', '[1]', '"a"', '[' * 30000]) {
          s.command(async, '/settings try $bad');
          expect(s.runtime.trying, isFalse);
        }
      });
    });

    test('ends when a publish turns remote control off', () {
      fakeAsync((async) {
        final s = _Server()..start(async);
        s.command(
          async,
          draft({
            'ui': {'title': 'Draft'},
          }),
        );
        s
          ..version = 2
          ..published = {
            'tracking': {'remoteControl': false},
          };
        s.announce(async);
        async.elapse(const Duration(seconds: 3));
        expect(s.runtime.trying, isFalse);
        expect(s.runtime.roomTags()['settings'], '2');
      });
    });

    test('needs remote control, and a draft cannot take away its own off switch', () {
      fakeAsync((async) {
        final s = _Server(config: remoteConfig.copyWith(remoteControl: false))..start(async);
        s.command(async, draft({'ui': <String, Object?>{}}));
        expect(s.reply, 'This app has turned remote control off.');
        LogSpyRuntime.reset();
        final t = _Server()..start(async);
        t.command(
          async,
          draft({
            'tracking': {'remoteControl': false},
          }),
        );
        t.command(async, '/settings try off');
        expect(t.runtime.trying, isFalse);
      });
    });
  });
}
