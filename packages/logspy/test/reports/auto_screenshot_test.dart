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

import '../support/memory_store.dart';
import '../transport/fake_channel.dart';

const String _fakePng =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

LogSpyRemoteSettings _settings(Map<String, Object?> reportsJson, [int version = 1]) =>
    LogSpyRemoteSettings.fromJson({
      'version': version,
      'settings': {'reports': reportsJson},
    })!;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(LogSpyRuntime.reset);

  test('parses reports.autoScreenshot from remote settings', () {
    final on = _settings({'errors': true, 'autoScreenshot': true});
    expect(on.reports.autoScreenshot, isTrue);
    expect(on.reports.toJson()['autoScreenshot'], isTrue);

    final off = _settings({'errors': true, 'autoScreenshot': false});
    expect(off.reports.autoScreenshot, isFalse);

    final unset = _settings({'errors': true});
    expect(unset.reports.autoScreenshot, isNull);
  });

  test('attaches auto screenshot with cooldown and strips base64 from LastRunStore', () {
    fakeAsync((async) {
      final posts = <Map<String, Object?>>[];
      final store = MemoryStore();
      var shots = 0;
      final runtime = LogSpyRuntime.forTest(
        const LogSpyConfig(
          enabled: true,
          server: 'localhost:9999',
          project: 'shop',
          allowReports: true,
          allowScreenshot: true,
        ),
        activate: true,
        reportStore: store,
        httpClient: MockClient((request) async {
          if (request.url.path == '/api/v1/reports/events') {
            posts.add(jsonDecode(request.body) as Map<String, Object?>);
            return http.Response('{"data":{"accepted":1,"issueIds":["iss-1"]}}', 200);
          }
          return http.Response('{"data":{"address":"room-1","name":"n"}}', 200);
        }),
        channelFactory: (_) => FakeChannel(),
      );
      runtime.screenshotCapture = () async {
        shots++;
        return _fakePng;
      };
      final start = DateTime.utc(2026, 1, 1);
      runtime.reporter.now = () => start.add(async.elapsed);
      runtime.applySettings(_settings({'errors': true, 'autoScreenshot': true}));
      runtime.reporter.load();
      runtime.socket.start('device');
      async.flushMicrotasks();

      // First error captures auto screenshot.
      runtime.reporter.log(
        LogSpyLogEntry(
          id: 'e1',
          time: start,
          level: LogSpyLevel.error,
          text: 'Boom one',
          source: LogSpySource.flutterError,
        ),
        route: '/checkout',
      );
      async.flushMicrotasks();
      expect(shots, 1);

      // Persisted LastRunStore must NOT contain raw screenshot data URL.
      final persisted = store.slots['reports'] ?? '';
      expect(persisted, isNot(contains('data:image/png;base64')));

      // Second error within 5s cooldown must NOT trigger a second screenshot.
      async.elapse(const Duration(seconds: 1));
      runtime.reporter.log(
        LogSpyLogEntry(
          id: 'e2',
          time: start.add(const Duration(seconds: 1)),
          level: LogSpyLevel.error,
          text: 'Boom two',
          source: LogSpySource.flutterError,
        ),
        route: '/checkout',
      );
      async.flushMicrotasks();
      expect(shots, 1);

      // Advance past sendDelay so both batches upload.
      async.elapse(const Duration(seconds: 3));
      async.flushMicrotasks();
      final events = [
        for (final post in posts) ...(post['events'] as List).cast<Map<String, Object?>>(),
      ];
      expect(events, hasLength(2));
      expect(events.first['screenshot'], _fakePng);
      expect(events.first['screenshotSource'], 'auto');
      expect(events[1]['screenshot'], isNull);

      // After cooldown (5s+), next error captures again.
      async.elapse(const Duration(seconds: 3));
      runtime.reporter.log(
        LogSpyLogEntry(
          id: 'e3',
          time: start.add(const Duration(seconds: 7)),
          level: LogSpyLevel.error,
          text: 'Boom three',
          source: LogSpySource.flutterError,
        ),
        route: '/checkout',
      );
      async.flushMicrotasks();
      expect(shots, 2);
    });
  });

  test('auto screenshot stays off when allowScreenshot is false', () {
    fakeAsync((async) {
      var shots = 0;
      final runtime = LogSpyRuntime.forTest(
        const LogSpyConfig(
          enabled: true,
          server: 'localhost:9999',
          allowReports: true,
          allowScreenshot: false,
        ),
        activate: true,
        httpClient:
            MockClient((_) async => http.Response('{"data":{"address":"r","name":"n"}}', 200)),
        channelFactory: (_) => FakeChannel(),
      );
      runtime.screenshotCapture = () async {
        shots++;
        return _fakePng;
      };
      runtime.applySettings(_settings({'errors': true, 'autoScreenshot': true}));
      runtime.reporter.log(
        LogSpyLogEntry(
          id: 'e1',
          time: DateTime.utc(2026, 1, 1),
          level: LogSpyLevel.error,
          text: 'Blocked shot',
          source: LogSpySource.flutterError,
        ),
        route: '/',
      );
      async.flushMicrotasks();
      expect(shots, 0);
    });
  });

  test('submitManualReport uploads screenshot and returns issueId', () async {
    Map<String, Object?>? sent;
    final runtime = LogSpyRuntime.forTest(
      const LogSpyConfig(
        enabled: true,
        server: 'localhost:9999',
        project: 'shop',
        allowReports: true,
        allowScreenshot: true,
      ),
      activate: true,
      httpClient: MockClient((request) async {
        sent = jsonDecode(request.body) as Map<String, Object?>;
        return http.Response('{"success":true,"data":{"accepted":1,"issueIds":["abc12345"]}}', 200);
      }),
    );
    final res = await runtime.reporter.submitManualReport(
      title: 'Checkout layout overlap',
      note: 'Observed on iPhone SE',
      severity: 'high',
      screenshotDataUrl: _fakePng,
      screenshotCaption: 'Annotated',
    );
    expect(res.ok, isTrue);
    expect(res.issueId, 'abc12345');
    final ev = ((sent!['events'] as List).first as Map<String, Object?>);
    expect(ev['source'], 'manual');
    expect(ev['type'], 'ManualReport:HIGH');
    expect(ev['screenshot'], _fakePng);
    expect(ev['screenshotSource'], 'manual');
    expect(ev['screenshotCaption'], 'Annotated');
  });
}
