import 'dart:convert';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/model/entries.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../transport/fake_channel.dart';
import 'remote_harness.dart';

LogSpyRemoteSettings _settings(Map<String, Object?> settings, [int version = 1]) =>
    LogSpyRemoteSettings.parse({
      'success': true,
      'data': {'version': version, 'settings': settings},
    })!;

LogSpyRuntime _installed([LogSpyConfig config = remoteConfig]) => LogSpyRuntime.forTest(
      config,
      activate: true,
      install: true,
      httpClient: MockClient((_) async => http.Response('', 404)),
      channelFactory: (_) => FakeChannel(),
    );

Map<String, Object?> _capture(String name, bool value) => {
      'capture': {name: value},
    };

Map<String, Object?> _mode(String mode) => {
      'tracking': {'mode': mode},
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(LogSpyRuntime.reset);

  group('tracking mode', () {
    final onDemand = remoteConfig.copyWith(tracking: LogSpyTracking.onDemand);

    test('the server cannot turn an on-demand app into always', () async {
      final r = LogSpyRuntime.forTest(onDemand, activate: true);
      r.applySettings(_settings(_mode('always')));
      await r.loadTracking();
      expect(r.tracking.value, isFalse);
      expect(r.effectiveTracking, LogSpyTracking.onDemand);
    });

    test('clearing the server mode goes back to the app own', () {
      final r = LogSpyRuntime.forTest(remoteConfig, activate: true);
      r.applySettings(_settings(_mode('on-demand')));
      expect(r.tracking.value, isFalse);
      r.applySettings(_settings(const {}, 2));
      expect(r.tracking.value, isTrue);
    });

    test('the saved choice of the tester wins over app and server', () async {
      SharedPreferences.setMockInitialValues({LogSpyRuntime.trackingKey: false});
      final r = LogSpyRuntime.forTest(remoteConfig, activate: true);
      r.applySettings(_settings(_mode('on-demand')));
      await r.loadTracking();
      r.applySettings(_settings(_mode('always'), 2));
      expect(r.tracking.value, isFalse);
      r.applySettings(_settings(const {}, 3));
      expect(r.tracking.value, isFalse);
    });

    test('a saved on stays on when the server asks for on-demand', () async {
      SharedPreferences.setMockInitialValues({LogSpyRuntime.trackingKey: true});
      final r = LogSpyRuntime.forTest(remoteConfig, activate: true);
      await r.loadTracking();
      r.applySettings(_settings(_mode('on-demand')));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(r.tracking.value, isTrue);
    });
  });

  group('hooks follow the merged value', () {
    test('capture.errors, live and back', () {
      final outer = FlutterError.onError;
      void quiet(FlutterErrorDetails _) {}
      FlutterError.onError = quiet;
      addTearDown(() => FlutterError.onError = outer);
      final r = _installed();
      expect(FlutterError.onError, isNot(same(quiet)));

      r.applySettings(_settings(_capture('errors', false)));
      expect(FlutterError.onError, same(quiet));
      FlutterError.onError!(FlutterErrorDetails(exception: StateError('off')));
      expect(r.store.logs, isEmpty);

      r.applySettings(_settings(const {}, 2));
      FlutterError.onError!(FlutterErrorDetails(exception: StateError('on again')));
      expect(r.store.logs.single.text, contains('on again'));
      LogSpyRuntime.reset();
      expect(FlutterError.onError, same(quiet));
    });

    test('a handler wrapped by another package records nothing while off', () {
      final outer = FlutterError.onError;
      FlutterError.onError = (_) {};
      addTearDown(() => FlutterError.onError = outer);
      final r = _installed();
      final ours = FlutterError.onError!;
      // ignore: unnecessary_lambdas
      FlutterError.onError = (details) => ours(details);
      r.applySettings(_settings(_capture('errors', false)));
      FlutterError.onError!(FlutterErrorDetails(exception: StateError('off')));
      expect(r.store.logs, isEmpty);
      r.applySettings(_settings(const {}, 2));
      FlutterError.onError!(FlutterErrorDetails(exception: StateError('once')));
      expect(r.store.logs, hasLength(1));
    });

    test('capture.debugPrint, live and back', () {
      final original = debugPrint;
      final r = _installed();
      final ours = debugPrint;
      expect(ours, isNot(same(original)));
      // It stays while off, so that the print of such a text is left out too.
      r.applySettings(_settings(_capture('debugPrint', false)));
      expect(debugPrint, same(ours));
      r.applySettings(_settings(const {}, 2));
      expect(debugPrint, same(ours));
      LogSpyRuntime.reset();
      expect(debugPrint, same(original));
    });

    test('capture.ioHttpClient, live and back', () {
      final before = HttpOverrides.current;
      final r = _installed();
      final ours = HttpOverrides.current;
      expect(ours, isNot(same(before)));
      r.applySettings(_settings(_capture('ioHttpClient', false)));
      expect(HttpOverrides.current, same(before));
      r.applySettings(_settings(const {}, 2));
      expect(HttpOverrides.current.runtimeType, ours.runtimeType);
    }, testOn: 'vm');

    test('keepLastRun, live and back', () {
      final r = _installed();
      expect(r.lastRun!.keep, isFalse);
      r.applySettings(_settings({
        'tracking': {'keepLastRun': true},
      }));
      expect(r.lastRun!.keep, isTrue);
      expect(r.recorder.onItem, isNotNull);
      r.applySettings(_settings(const {}, 2));
      expect(r.lastRun!.keep, isFalse);
      expect(r.recorder.onItem, isNull);
    });

    test('a switch from the cache covers what was captured while it was read', () async {
      SharedPreferences.setMockInitialValues({
        LogSpyRemoteSettings.prefsKey: jsonEncode(
          _settings(_capture('errors', false)).toJson(),
        ),
      });
      final r = _installed();
      r.emitLog(level: LogSpyLevel.error, parts: ['early boom'], source: LogSpySource.flutterError);
      r.emitLog(level: LogSpyLevel.log, parts: ['early line'], source: LogSpySource.integration);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final sent = jsonEncode(r.socket.history);
      expect(sent, contains('early line'));
      expect(sent, isNot(contains('early boom')));
      expect(r.recorder.length, greaterThan(0));
    });
  });
}
