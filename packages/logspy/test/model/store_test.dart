import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/model/entries.dart';
import 'package:logspy/src/model/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

LogSpyLogEntry _log(
  String id, {
  LogSpyLevel level = LogSpyLevel.log,
  String? tag,
}) =>
    LogSpyLogEntry(
      id: id,
      time: DateTime(2024),
      level: level,
      text: id,
      source: LogSpySource.api,
      tag: tag,
    );

LogSpyNetworkEntry _req(String id, {String? contentType, int readyState = 4}) => LogSpyNetworkEntry(
      id: id,
      method: 'GET',
      url: Uri.parse('https://x.test/$id'),
      startTime: DateTime(2024),
      source: 'io',
    )
      ..contentType = contentType
      ..readyState = readyState;

LogSpyRouteEntry _route(int i) => LogSpyRouteEntry(
      time: DateTime.fromMillisecondsSinceEpoch(i),
      operation: 'push',
      kind: 'page',
      name: 'r$i',
    );

void main() {
  late LogSpyStore store;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    store = LogSpyStore();
  });
  tearDown(() => store.dispose());

  group('caps', () {
    test('logs keep the newest maxLogs', () {
      for (var i = 0; i < LogSpyStore.maxLogs + 25; i++) {
        store.addLog(_log('l$i'));
      }
      expect(store.logs.length, LogSpyStore.maxLogs);
      expect(store.logs.first.id, 'l25');
      expect(store.logs.last.id, 'l${LogSpyStore.maxLogs + 24}');
    });

    test('requests keep the newest maxRequests and forget dropped ids', () {
      for (var i = 0; i < LogSpyStore.maxRequests + 5; i++) {
        store.upsertRequest(_req('q$i'));
      }
      expect(store.requests.length, LogSpyStore.maxRequests);
      expect(store.requests.first.id, 'q5');
      // A dropped id is accepted as new again.
      store.upsertRequest(_req('q0'));
      expect(store.requests.last.id, 'q0');
    });

    test('routes keep the newest maxRoutes', () {
      for (var i = 0; i < LogSpyStore.maxRoutes + 3; i++) {
        store.addRoute(_route(i));
      }
      expect(store.routes.length, LogSpyStore.maxRoutes);
      expect(store.routes.first.name, 'r3');
    });

    test('upserting the same request twice keeps one row', () {
      final r = _req('same');
      store.upsertRequest(r);
      store.upsertRequest(r);
      expect(store.requests, hasLength(1));
    });

    test('exposed lists are unmodifiable copies', () {
      store.addLog(_log('a'));
      expect(() => store.logs.add(_log('b')), throwsUnsupportedError);
      expect(() => store.requests.clear(), throwsUnsupportedError);
      expect(() => store.routes.clear(), throwsUnsupportedError);
    });
  });

  group('settings filter', () {
    test('keepLogs false drops logs, requests and routes', () async {
      await store.updateSettings(const LogSpySettings(keepLogs: false));
      store.addLog(_log('a'));
      store.upsertRequest(_req('r'));
      store.addRoute(_route(1));
      expect(store.logs, isEmpty);
      expect(store.requests, isEmpty);
      expect(store.routes, isEmpty);
      expect(store.keeps(_log('a')), isFalse);
    });

    test('levels filter logs', () async {
      await store
          .updateSettings(const LogSpySettings(levels: {LogSpyLevel.error, LogSpyLevel.warn}));
      store.addLog(_log('a', level: LogSpyLevel.info));
      store.addLog(_log('b', level: LogSpyLevel.error));
      store.addLog(_log('c', level: LogSpyLevel.warn));
      expect(store.logs.map((e) => e.id), ['b', 'c']);
    });

    test('muted tags are dropped, untagged lines are kept', () async {
      await store.updateSettings(const LogSpySettings(mutedTags: {'noisy'}));
      store.addLog(_log('a', tag: 'noisy'));
      store.addLog(_log('b', tag: 'quiet'));
      store.addLog(_log('c'));
      expect(store.logs.map((e) => e.id), ['b', 'c']);
    });

    test('errors lists only error entries', () {
      store.addLog(_log('a'));
      store.addLog(_log('b', level: LogSpyLevel.error));
      expect(store.errors.map((e) => e.id), ['b']);
    });

    test('errors survive after maxLogs ordinary lines and cap at maxErrors', () {
      store.addLog(_log('e0', level: LogSpyLevel.error));
      for (var i = 0; i < LogSpyStore.maxLogs + 10; i++) {
        store.addLog(_log('l$i'));
      }
      expect(store.logs.any((e) => e.id == 'e0'), isFalse);
      expect(store.errors.map((e) => e.id), ['e0']);
      expect(store.unseenErrorCount, 1);

      final snap = store.clearWithUndo();
      expect(store.errors, isEmpty);
      store.restore(snap);
      expect(store.errors.map((e) => e.id), ['e0']);
      expect(store.unseenErrorCount, 1);

      store.markErrorsSeen();
      expect(store.unseenErrorCount, 0);
      expect(store.errors.map((e) => e.id), ['e0']);

      for (var i = 1; i <= LogSpyStore.maxErrors + 10; i++) {
        store.addLog(_log('e$i', level: LogSpyLevel.error));
      }
      expect(store.errors.length, LogSpyStore.maxErrors);
      expect(store.errors.first.id, 'e11');
      expect(store.errors.last.id, 'e${LogSpyStore.maxErrors + 10}');
      expect(store.unseenErrorCount, LogSpyStore.maxErrors);
    });

    test('showsRequest hides finished requests of excluded kinds only', () async {
      await store.updateSettings(const LogSpySettings(networkKinds: {LogSpyNetworkKind.api}));
      expect(store.showsRequest(_req('a', contentType: 'image/png')), isFalse);
      expect(store.showsRequest(_req('b', contentType: 'application/json')), isTrue);
      expect(store.showsRequest(_req('c', contentType: 'image/png', readyState: 1)), isTrue);
    });

    test('clear empties every list', () {
      store
        ..addLog(_log('a'))
        ..upsertRequest(_req('r'))
        ..addRoute(_route(1))
        ..clear();
      expect(store.logs, isEmpty);
      expect(store.requests, isEmpty);
      expect(store.routes, isEmpty);
    });

    test('clearWithUndo and restore keep entries added meanwhile', () {
      store
        ..addLog(_log('old', level: LogSpyLevel.error))
        ..upsertRequest(_req('r1'))
        ..addRoute(_route(1));
      final snap = store.clearWithUndo();
      expect(store.logs, isEmpty);
      expect(store.requests, isEmpty);
      expect(store.routes, isEmpty);
      expect(store.unseenErrorCount, 0);

      store
        ..addLog(_log('new', level: LogSpyLevel.error))
        ..upsertRequest(_req('r2'))
        ..addRoute(_route(2));
      store.restore(snap);

      expect(store.logs.map((e) => e.id), ['old', 'new']);
      expect(store.requests.map((r) => r.id), ['r1', 'r2']);
      expect(store.routes.map((r) => r.name), ['r1', 'r2']);
      expect(store.unseenErrorCount, 2);
    });
  });

  group('persistence', () {
    test('settings round-trip through SharedPreferences', () async {
      const saved = LogSpySettings(
        keepLogs: false,
        levels: {LogSpyLevel.warn, LogSpyLevel.error},
        networkKinds: {LogSpyNetworkKind.api, LogSpyNetworkKind.other},
        mutedTags: {'a', 'b'},
      );
      await store.updateSettings(saved);
      final raw = (await SharedPreferences.getInstance()).getString('logspy.settings.v1')!;
      final json = jsonDecode(raw) as Map<String, Object?>;
      expect(json['keepLogs'], false);
      expect(json['levels'], ['warn', 'error']);

      final again = LogSpyStore();
      addTearDown(again.dispose);
      await again.loadSettings();
      expect(again.settings.keepLogs, isFalse);
      expect(again.settings.levels, {LogSpyLevel.warn, LogSpyLevel.error});
      expect(again.settings.networkKinds, {LogSpyNetworkKind.api, LogSpyNetworkKind.other});
      expect(again.settings.mutedTags, {'a', 'b'});
    });

    test('defaults when nothing is saved', () async {
      await store.loadSettings();
      expect(store.settings.keepLogs, isTrue);
      expect(store.settings.levels, LogSpyLevel.values.toSet());
      expect(store.settings.networkKinds, LogSpyNetworkKind.values.toSet());
      expect(store.settings.mutedTags, isEmpty);
    });

    test('unknown level names are ignored and garbage falls back to defaults', () async {
      SharedPreferences.setMockInitialValues({
        'logspy.settings.v1': jsonEncode({
          'keepLogs': true,
          'levels': ['warn', 'bogus', 7],
          'networkKinds': 'not a list',
          'mutedTags': ['x', 3],
        }),
      });
      await store.loadSettings();
      expect(store.settings.levels, {LogSpyLevel.warn});
      expect(store.settings.networkKinds, LogSpyNetworkKind.values.toSet());
      expect(store.settings.mutedTags, {'x'});

      SharedPreferences.setMockInitialValues({'logspy.settings.v1': '[1,2]'});
      final other = LogSpyStore();
      addTearDown(other.dispose);
      await other.loadSettings();
      expect(other.settings.keepLogs, isTrue);

      SharedPreferences.setMockInitialValues({'logspy.settings.v1': 'not json'});
      final broken = LogSpyStore();
      addTearDown(broken.dispose);
      await broken.loadSettings(); // fails quietly
      expect(broken.settings.keepLogs, isTrue);
    });

    test('copyWith replaces only what is given', () {
      const base = LogSpySettings(mutedTags: {'a'});
      final copy = base.copyWith(keepLogs: false);
      expect(copy.keepLogs, isFalse);
      expect(copy.mutedTags, {'a'});
      expect(copy.levels, base.levels);
    });
  });

  group('notifications', () {
    test('are throttled to one per 150 ms', () {
      fakeAsync((async) {
        final s = LogSpyStore();
        var calls = 0;
        s.addListener(() => calls++);
        for (var i = 0; i < 50; i++) {
          s.addLog(_log('a$i'));
        }
        expect(calls, 0);
        async.elapse(const Duration(milliseconds: 149));
        expect(calls, 0);
        async.elapse(const Duration(milliseconds: 1));
        expect(calls, 1);
        s.addLog(_log('later'));
        async.elapse(const Duration(milliseconds: 150));
        expect(calls, 2);
        s.dispose();
      });
    });

    test('clear notifies at once and cancels the pending timer', () {
      fakeAsync((async) {
        final s = LogSpyStore();
        var calls = 0;
        s.addListener(() => calls++);
        s.addLog(_log('a'));
        s.clear();
        expect(calls, 1);
        async.elapse(const Duration(seconds: 1));
        expect(calls, 1);
        s.dispose();
      });
    });

    test('nothing fires after dispose', () {
      fakeAsync((async) {
        final s = LogSpyStore();
        var calls = 0;
        s.addListener(() => calls++);
        s.addLog(_log('a'));
        s.dispose();
        async.elapse(const Duration(seconds: 1));
        expect(calls, 0);
      });
    });
  });
}
