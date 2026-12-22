import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/integration.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/format/redact.dart';
import 'package:logspy/src/model/entries.dart';
import 'package:logspy/src/model/store.dart';
import 'package:logspy/src/protocol/messages.dart';
import 'package:logspy/src/transport/room.dart';
import 'package:logspy/src/transport/socket.dart';
import 'package:shared_preferences/shared_preferences.dart';

const LogSpyConfig _config = LogSpyConfig(enabled: true, server: 'localhost:1');

Future<void> _settle([int ms = 0]) async {
  await Future<void>.delayed(Duration(milliseconds: ms));
  await Future<void>.delayed(Duration.zero);
}

List<LogSpyLogEntry> _uncaught() => LogSpyRuntime.instance!.store.logs
    .where((l) => l.source == LogSpySource.uncaughtError)
    .toList();

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(LogSpyRuntime.reset);

  group('console', () {
    late LogSpyRuntime runtime;
    late DebugPrintCallback original;

    setUp(() {
      original = debugPrint;
      debugPrint = debugPrintSynchronously;
      runtime = LogSpyRuntime.forTest(_config);
    });

    tearDown(() {
      runtime.console.uninstallDebugPrint();
      debugPrint = original;
    });

    T inZone<T>(T Function() body) => runZoned(
          () => runZoned(body, zoneSpecification: runtime.console.zoneSpecification),
          zoneSpecification: ZoneSpecification(print: (self, parent, zone, line) {}),
        );

    List<String> texts() => [for (final l in runtime.store.logs) l.text];

    test('rehook over a wrapper that calls ours records once and does not recurse', () async {
      final seen = <String?>[];
      debugPrint = (String? message, {int? wrapWidth}) => seen.add(message);
      runtime.console.installDebugPrint();
      final ours = debugPrint;
      void wrapper(String? message, {int? wrapWidth}) => ours(message, wrapWidth: wrapWidth);
      debugPrint = wrapper;
      runtime.console.rehookDebugPrint();
      inZone(() => debugPrint('once'));
      await _settle();
      expect(seen, ['once']);
      expect(texts(), ['once']);
      runtime.console.uninstallDebugPrint();
      expect(identical(debugPrint, wrapper), isTrue);
      debugPrint('after');
      await _settle();
      expect(seen, ['once', 'after']);
      expect(texts(), ['once']);
    });

    test('a print that is only part of a wrapped debugPrint is recorded', () async {
      runtime.console.installDebugPrint();
      inZone(() {
        debugPrint('the answer is true and this line is long enough to wrap', wrapWidth: 20);
        // ignore: avoid_print
        print('true');
      });
      await _settle();
      expect(texts(), hasLength(2));
      expect(texts().last, 'true');
    });

    test('each wrapped line is dropped once when printed line by line', () async {
      debugPrint = (String? message, {int? wrapWidth}) {
        for (final line in debugWordWrap(message!, wrapWidth!)) {
          // ignore: avoid_print
          print(line);
        }
      };
      runtime.console.installDebugPrint();
      final message = 'word ' * 12;
      final first = debugWordWrap(message, 20).first;
      inZone(() => debugPrint(message, wrapWidth: 20));
      await _settle();
      expect(texts(), [message]);
      for (var i = 0; i < 3; i++) {
        // ignore: avoid_print
        inZone(() => print(first));
      }
      await _settle();
      // Every remembered copy was used by the wrapper's own prints.
      expect(texts(), hasLength(4));
    });

    test('an endless box is flushed by line count', () {
      fakeAsync((async) {
        inZone(() {
          // ignore: avoid_print
          print('┌──');
          for (var i = 0; i < 2500; i++) {
            // ignore: avoid_print
            print('│ $i');
          }
        });
        async.elapse(const Duration(milliseconds: 1));
        expect(runtime.store.logs, isNotEmpty);
        expect(runtime.store.logs.first.text.split('\n').length, lessThanOrEqualTo(2000));
      });
    });

    test('an endless box is flushed by size', () {
      fakeAsync((async) {
        inZone(() {
          // ignore: avoid_print
          print('┌──');
          for (var i = 0; i < 30; i++) {
            // ignore: avoid_print
            print('│ ${'x' * 10000}');
          }
        });
        async.elapse(const Duration(milliseconds: 1));
        expect(runtime.store.logs, isNotEmpty);
        expect(runtime.store.logs.first.text.length, lessThan(220000));
      });
    });

    test('a box that keeps growing is flushed one second after its first line', () {
      fakeAsync((async) {
        // ignore: avoid_print
        inZone(() => print('┌──'));
        for (var i = 0; i < 15; i++) {
          async.elapse(const Duration(milliseconds: 100));
          // ignore: avoid_print
          inZone(() => print('│ $i'));
        }
        expect(runtime.store.logs, isNotEmpty);
      });
    });

    test('a line printed while paused is not recorded after resume', () async {
      runtime.console.installDebugPrint();
      inZone(() {
        runtime.paused = true;
        // ignore: avoid_print
        print('secret print');
        debugPrint('secret debugPrint');
        runtime.paused = false;
      });
      await _settle();
      expect(texts(), isEmpty);
    });

    test('a line printed before pause is still recorded', () async {
      runtime.console.installDebugPrint();
      inZone(() {
        // ignore: avoid_print
        print('before print');
        debugPrint('before debugPrint');
        runtime.paused = true;
      });
      await _settle();
      expect(texts(), ['before print', 'before debugPrint']);
    });
  });

  group('pause during a request', () {
    test('the response is not stored or sent, and the row finishes', () {
      final runtime = LogSpyRuntime.forTest(_config, activate: true);
      final call = LogSpyIntegration.startRequest(
        method: 'GET',
        url: Uri.parse('https://api.test/card'),
        source: 'x',
      )!;
      final sent = runtime.socket.historyLength;
      runtime.paused = true;
      call
        ..headers(status: 200, headers: const [MapEntry('x-card', 'header-secret')])
        ..requestBody('request-secret')
        ..complete(body: 'body-secret');
      final row = runtime.store.requests.single;
      expect(row.isDone, isTrue);
      expect(row.status, 200);
      expect(row.isFailed, isFalse);
      expect(row.requestBody, isNull);
      expect(row.responseBody, isNull);
      expect(row.responseHeaders, isEmpty);
      expect(runtime.socket.historyLength, sent + 1, reason: 'the finished row is sent');
      expect(row.toWire().toString(), isNot(contains('secret')));
    });

    test('a failure while paused finishes the row', () {
      final runtime = LogSpyRuntime.forTest(_config, activate: true);
      final call = LogSpyIntegration.startRequest(
        method: 'GET',
        url: Uri.parse('https://api.test/card'),
        source: 'x',
      )!;
      final sent = runtime.socket.historyLength;
      runtime.paused = true;
      call.fail('cut');
      expect(runtime.store.requests.single.isDone, isTrue);
      expect(runtime.socket.historyLength, sent + 1);
    });
  });

  test('redaction ignores the case of configured names', () {
    final out = redactHeaders(const [MapEntry('x-session', 's')], {'X-Session'});
    expect(out.single.value, '<redacted>');
  });

  group('run', () {
    Future<void> run(FutureOr<void> Function() body,
            {LogSpyConfig config = _config, void Function(Object, StackTrace)? onError}) =>
        LogSpy.run(body, config: config, onError: onError).timeout(const Duration(seconds: 2));

    final bodies = <String, FutureOr<void> Function(Object)>{
      'sync': (e) => throw e,
      'async': (e) async {
        await Future<void>.delayed(Duration.zero);
        throw e;
      },
    };

    for (final MapEntry(key: kind, value: body) in bodies.entries) {
      test('a $kind error from body completes the future with it', () async {
        final error = StateError('body $kind');
        final parent = <Object>[];
        Object? caught;
        final done = Completer<void>();
        unawaited(runZonedGuarded(() async {
          try {
            await run(() => body(error));
          } catch (e) {
            caught = e;
          }
          done.complete();
        }, (e, _) => parent.add(e)));
        await done.future;
        await _settle(10);
        expect(caught, same(error));
        expect(parent, isEmpty);
        expect(_uncaught(), hasLength(1));
      });

      test('a $kind error from an unawaited run reaches the parent zone once', () async {
        final error = StateError('unawaited $kind');
        final parent = <Object>[];
        runZonedGuarded(() {
          unawaited(LogSpy.run(() => body(error), config: _config));
        }, (e, _) => parent.add(e));
        await _settle(20);
        expect(parent, [same(error)]);
        expect(_uncaught(), hasLength(1));
      });

      for (final config in [_config, LogSpyConfig.disabled]) {
        test('onError gets a $kind body error once (enabled: ${config.enabled})', () async {
          final error = StateError('handled $kind');
          final handled = <Object>[];
          await run(() => body(error), config: config, onError: (e, _) => handled.add(e));
          await _settle(10);
          expect(handled, [same(error)]);
          if (config.enabled) expect(_uncaught(), hasLength(1));
        });
      }
    }
  });

  group('server scheme', () {
    LogSpyEndpoints endpoints(String server, {bool? ssl}) => LogSpyRuntime.forTest(
          LogSpyConfig(enabled: true, server: server, ssl: ssl),
        ).endpoints;

    test('https and wss turn TLS on when ssl is unset', () {
      expect(endpoints('https://a.b').httpBase, 'https://a.b');
      expect(endpoints(' WSS://a.b/x/').wsBase, 'wss://a.b/x');
      expect(endpoints('http://a.b').ssl, isFalse);
      expect(endpoints('a.b').ssl, isFalse);
    });

    test('an explicit ssl wins', () {
      expect(endpoints('https://a.b', ssl: false).ssl, isFalse);
      expect(endpoints('http://a.b', ssl: true).ssl, isTrue);
    });
  });

  group('byte budgets', () {
    const budget = 24 * 1024 * 1024;

    LogSpySocket socket() => LogSpySocket(
          endpoints: LogSpyEndpoints('srv:1', ssl: false),
          project: 'p',
          title: 't',
          diagnostics: LogSpyRuntime.forTest(_config).diagnostics,
          onRequest: (_) {},
          onDebuggerJoined: () {},
        );

    test('the socket history drops the oldest large messages', () {
      final s = socket();
      final big = 'x' * (1024 * 1024);
      for (var i = 0; i < 40; i++) {
        s.broadcast(makeMessage('network', {'id': '$i', 'response': big}));
      }
      expect(s.historyLength, inInclusiveRange(20, 24));
      s.broadcast(makeMessage('network', {'id': 'huge', 'response': 'x' * (budget + 1)}));
      expect(s.historyLength, 1);
    });

    test('the store drops the oldest large requests', () {
      final store = LogSpyStore();
      addTearDown(store.dispose);
      final big = 'x' * (1024 * 1024);
      LogSpyNetworkEntry entry(String id) => LogSpyNetworkEntry(
            id: id,
            method: 'GET',
            url: Uri.parse('https://x.test/$id'),
            startTime: DateTime(2024),
            source: 'io',
          );
      final small = entry('small');
      store.upsertRequest(small);
      for (var i = 0; i < 40; i++) {
        final e = entry('$i');
        store.upsertRequest(e);
        // The body arrives later, on the same entry.
        e.responseBody = big;
        store.upsertRequest(e);
      }
      int total() => store.requests.fold(0, (n, e) => n + (e.responseBody?.length ?? 0));
      expect(total(), lessThanOrEqualTo(budget));
      expect(store.requests.last.id, '39');
      expect(store.requests, contains(small), reason: 'dropping it would free nothing');
      store.upsertRequest(entry('huge')..responseBody = 'x' * (budget + 1));
      expect(store.requests.last.id, 'huge');
      expect(total(), budget + 1);
      store.clear();
      for (var i = 0; i < 3; i++) {
        store.upsertRequest(entry('n$i')..responseBody = big);
      }
      expect(store.requests, hasLength(3));
    });
  });

  group('add-on log source', () {
    test('talker maps to the talker source, anything else to integration', () {
      final runtime = LogSpyRuntime.forTest(_config, activate: true);
      for (final source in ['talker', 'other', null]) {
        LogSpyIntegration.log(level: LogSpyLevel.info, parts: ['x'], source: source);
      }
      expect([for (final l in runtime.store.logs) l.source],
          [LogSpySource.talker, LogSpySource.integration, LogSpySource.integration]);
    });
  });
}
