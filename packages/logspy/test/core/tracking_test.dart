// ignore: deprecated_member_use
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/model/entries.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'remote_harness.dart';

final LogSpyConfig _onDemand = remoteConfig.copyWith(tracking: LogSpyTracking.onDemand);

LogSpyRuntime _runtime([LogSpyConfig? config]) =>
    LogSpyRuntime.forTest(config ?? _onDemand, activate: true);

Future<bool?> _saved() async =>
    (await SharedPreferences.getInstance()).getBool(LogSpyRuntime.trackingKey);

LogSpyRouteEntry _route() => LogSpyRouteEntry(
    time: DateTime(2024), operation: 'push', kind: 'page', name: 'Cart', address: '/cart');

void _captureEverything(LogSpyRuntime r) {
  LogSpy.log('line');
  r.emitRoute(_route());
  final call = r.network.start(method: 'GET', url: Uri.parse('https://x.test/a'), source: 'io')!;
  call.complete(status: 200, body: 'ok');
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(LogSpyRuntime.reset);

  group('config', () {
    test('always is the default and copyWith changes it', () {
      expect(remoteConfig.tracking, LogSpyTracking.always);
      expect(_onDemand.tracking, LogSpyTracking.onDemand);
      expect(_onDemand.copyWith(title: 'x').tracking, LogSpyTracking.onDemand);
      expect(LogSpyConfig.fromEnvironment().tracking, LogSpyTracking.always);
      expect(LogSpyConfig.fromEnvironment().remoteControl, isTrue);
      expect(LogSpyConfig.fromEnvironment(remoteControl: false).remoteControl, isFalse);
    });
  });

  group('hold at start-up', () {
    test('replays with the original times when the saved choice is on', () async {
      SharedPreferences.setMockInitialValues({LogSpyRuntime.trackingKey: true});
      final r = _runtime();
      expect(LogSpy.tracking.value, isFalse);
      final before = DateTime.now();
      _captureEverything(r);
      expect(r.store.logs, isEmpty);
      expect(r.store.requests, isEmpty);
      expect(r.socket.historyLength, 0);
      final held = DateTime.now();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await r.loadTracking();
      expect(LogSpy.tracking.value, isTrue);
      expect(r.store.logs.single.text, 'line');
      expect(r.store.logs.single.time.isBefore(before), isFalse);
      expect(r.store.logs.single.time.isAfter(held), isFalse);
      expect(r.store.routes, hasLength(1));
      expect(r.store.requests.single.status, 200);
      expect(r.socket.historyLength, 3);
      expect(r.recorder.length, 3);
    });

    test('drops everything when there is no saved choice', () async {
      final r = _runtime();
      _captureEverything(r);
      final running =
          r.network.start(method: 'GET', url: Uri.parse('https://x.test/b'), source: 'io')!;
      await r.loadTracking();
      expect(LogSpy.tracking.value, isFalse);
      // Turning on later must not bring back what started before.
      LogSpy.startTracking();
      running.complete(status: 200, body: 'late');
      expect(r.store.logs, isEmpty);
      expect(r.store.routes, isEmpty);
      expect(r.store.requests, isEmpty);
      expect(r.socket.historyLength, 0);
      expect(r.recorder.length, 0);
      expect(await _saved(), isNot(false));
    });

    test('lines waiting from print are dropped too', () async {
      final r = _runtime();
      r.console.onPrint('printed');
      await r.loadTracking();
      await Future<void>.delayed(Duration.zero);
      expect(r.socket.historyLength, 0);
    });

    test('holds at most 300', () async {
      SharedPreferences.setMockInitialValues({LogSpyRuntime.trackingKey: true});
      final r = _runtime();
      for (var i = 0; i < LogSpyRuntime.maxHeld + 5; i++) {
        LogSpy.log('$i');
      }
      await r.loadTracking();
      expect(r.store.logs, hasLength(300));
      expect(r.store.logs.first.text, '5');
    });

    test('a choice made before the saved one is read wins', () async {
      SharedPreferences.setMockInitialValues({LogSpyRuntime.trackingKey: false});
      final r = _runtime();
      LogSpy.log('early');
      LogSpy.startTracking();
      expect(r.store.logs.single.text, 'early');
      await r.loadTracking();
      expect(LogSpy.tracking.value, isTrue);
      expect(await _saved(), isTrue);
    });

    test('always mode holds nothing', () {
      _runtime(remoteConfig);
      LogSpy.log('now');
      expect(LogSpyRuntime.instance!.store.logs, hasLength(1));
    });
  });

  group('persistence', () {
    test('onDemand remembers the choice', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      _runtime();
      LogSpy.startTracking();
      await pumpEventQueue();
      expect(await _saved(), isTrue);
      LogSpy.stopTracking();
      await pumpEventQueue();
      expect(await _saved(), isFalse);
    });

    test('always mode neither saves nor reads', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({LogSpyRuntime.trackingKey: false});
      final r = _runtime(remoteConfig);
      await r.loadTracking();
      expect(LogSpy.tracking.value, isTrue);
      SharedPreferences.setMockInitialValues({});
      LogSpy.stopTracking();
      await pumpEventQueue();
      expect(await _saved(), isNull);
    });
  });

  group('tracking off', () {
    test('captures nothing, errors included', () {
      final r = _runtime(remoteConfig);
      LogSpy.stopTracking();
      LogSpy.log('x');
      r.emitRoute(_route());
      r.recordZoneError(StateError('x'), StackTrace.current);
      r.console.onPrint('p');
      expect(r.network.wants(Uri.parse('https://x.test')), isFalse);
      expect(r.store.logs, isEmpty);
      expect(r.store.routes, isEmpty);
      expect(r.socket.historyLength, 0);
      expect(r.recorder.length, 0);
    });

    test('lines printed before the stop are kept', () async {
      final r = _runtime(remoteConfig);
      r.console.onPrint('before');
      LogSpy.stopTracking();
      expect(r.store.logs.single.text, 'before');
    });

    test('a running request is finished, without headers or body', () {
      final r = _runtime(remoteConfig);
      final call = r.network.start(method: 'GET', url: Uri.parse('https://x.test'), source: 'io')!;
      LogSpy.stopTracking();
      call.complete(status: 200, body: 'secret', headers: const [MapEntry('a', 'b')]);
      final entry = r.store.requests.single;
      expect(entry.isDone, isTrue);
      expect(entry.responseBody, isNull);
      expect(entry.responseHeaders, isEmpty);
      expect(entry.responseReason, 'Tracking was off');
    });

    test('the app pause wins over tracking', () {
      final r = _runtime(remoteConfig);
      LogSpy.pause();
      LogSpy.startTracking();
      LogSpy.log('x');
      expect(r.store.logs, isEmpty);
      expect(r.paused, isTrue);
    });

    test('errors still reach Flutter handlers', () {
      TestWidgetsFlutterBinding.ensureInitialized();
      final previous = FlutterError.onError;
      final seen = <FlutterErrorDetails>[];
      FlutterError.onError = seen.add;
      try {
        final r = LogSpyRuntime.ensure(remoteConfig.copyWith(
            capture: const LogSpyCapture(debugPrint: false, ioHttpClient: false)))!;
        r.setTracking(false);
        FlutterError.onError!(FlutterErrorDetails(exception: StateError('x')));
        expect(seen, hasLength(1));
        expect(r.store.logs, isEmpty);
      } finally {
        LogSpyRuntime.reset();
        FlutterError.onError = previous;
      }
    });
  });
}
