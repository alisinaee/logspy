import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/core/logspy.dart';
import 'package:logspy/src/model/entries.dart';
import 'package:logspy/src/model/store.dart';
import 'package:logspy/src/transport/room_memory.dart';
import 'package:logspy/src/transport/socket.dart';

import '../support/memory_room_store.dart';
import '../transport/fake_channel.dart';

const LogSpyConfig _config =
    LogSpyConfig(enabled: true, server: 'srv:1', project: 'proj', title: 'T');

LogSpyNetworkEntry _entry(String id, {int readyState = 4}) => LogSpyNetworkEntry(
      id: id,
      method: 'GET',
      url: Uri.parse('https://x.test/$id'),
      startTime: DateTime(2024),
      source: 'io',
    )..readyState = readyState;

void main() {
  tearDown(LogSpyRuntime.reset);

  group('lifecycle', () {
    test('forTest builds a runtime with no connection; activate sets instance', () {
      final plain = LogSpyRuntime.forTest(_config);
      expect(LogSpyRuntime.instance, isNull);
      expect(plain.socket.state.value, LogSpyConnection.off);
      final active = LogSpyRuntime.forTest(_config, activate: true);
      expect(LogSpyRuntime.instance, same(active));
      expect(LogSpy.isEnabled, isTrue);
    });

    test('reset clears the instance', () {
      LogSpyRuntime.forTest(_config, activate: true);
      LogSpyRuntime.reset();
      expect(LogSpyRuntime.instance, isNull);
      expect(LogSpy.isEnabled, isFalse);
    });

    test('ensure returns null when the config cannot connect', () {
      expect(LogSpyRuntime.ensure(LogSpyConfig.disabled), isNull);
      expect(LogSpyRuntime.instance, isNull);
    });

    test('endpoints follow ssl and server', () {
      final r = LogSpyRuntime.forTest(_config.copyWith(server: 'https://a.b/', ssl: true));
      expect(r.endpoints.server, 'a.b');
      expect(r.endpoints.httpBase, 'https://a.b');
    });

    test('debugLink is null until a room exists', () {
      expect(LogSpyRuntime.forTest(_config).debugLink, isNull);
    });
  });

  group('debugLink', () {
    final client = MockClient((_) async => http.Response(
        jsonEncode({
          'data': {'address': 'room-1'}
        }),
        200));

    test('of a runtime with a secret is the device list', () async {
      final r = LogSpyRuntime.forTest(
        const LogSpyConfig(enabled: true, server: 'srv:1', secret: 'hunter2', ssl: false),
        httpClient: client,
        channelFactory: (_) => FakeChannel(),
      );
      addTearDown(r.socket.stop);
      r.socket.start('d');
      await pumpEventQueue();
      expect(r.socket.room!.address, 'room-1');
      expect(r.debugLink, 'http://srv:1/#/room-list');
      expect(r.debugLink, isNot(contains('room-1')));
      expect(r.debugLink, isNot(contains('hunter2')));
    });

    test('of a remembered room shows once the server accepts it', () async {
      final store = MemoryRoomStore();
      LogSpyRoomMemory memory() =>
          LogSpyRoomMemory(store: store, server: 'http://srv:1', locked: false);
      await memory().save('old-room');
      final channel = FakeChannel();
      final r = LogSpyRuntime.forTest(
        _config.copyWith(ssl: false),
        roomMemory: memory(),
        httpClient: client,
        channelFactory: (_) => channel,
      );
      addTearDown(r.socket.stop);
      var notified = 0;
      r.changes.addListener(() => notified++);
      r.socket.start('d');
      await pumpEventQueue();
      expect(r.socket.state.value, LogSpyConnection.online);
      expect(r.debugLink, isNull);
      expect(notified, 0);

      channel.serverSend({
        'type': 'connect',
        'content': {
          'selfConnection': {'address': 'self-1', 'userId': 'Client'},
          'roomConnections': <Object?>[],
        },
      });
      await pumpEventQueue();
      expect(r.debugLink, 'http://srv:1/#/devtools?address=old-room&group=proj');
      expect(notified, 1);
    });
  });

  group('emitLog', () {
    test('stores the entry, queues the broadcast and records it', () {
      final r = LogSpyRuntime.forTest(_config);
      r.emitLog(
          level: LogSpyLevel.warn,
          parts: [
            'hello',
            5,
            {'a': 1}
          ],
          source: LogSpySource.api,
          tag: 'net');
      expect(r.store.logs, hasLength(1));
      final e = r.store.logs.single;
      expect(e.level, LogSpyLevel.warn);
      expect(e.text, 'hello 5 {a: 1}');
      expect(e.tag, 'net');
      expect(r.socket.historyLength, 1);
      expect(r.recorder.length, 1);
    });

    test('paused drops everything', () {
      final r = LogSpyRuntime.forTest(_config)..paused = true;
      r.emitLog(level: LogSpyLevel.log, parts: ['x'], source: LogSpySource.api);
      r.emitNetwork(_entry('a'));
      r.emitRoute(
          LogSpyRouteEntry(time: DateTime(2024), operation: 'push', kind: 'page', name: 'n'));
      expect(r.store.logs, isEmpty);
      expect(r.store.requests, isEmpty);
      expect(r.store.routes, isEmpty);
      expect(r.socket.historyLength, 0);
      expect(r.recorder.length, 0);
    });

    test('levels filtered by settings still reach the panel but not the store or recording',
        () async {
      final r = LogSpyRuntime.forTest(_config);
      await r.store.updateSettings(const LogSpySettings(levels: {LogSpyLevel.error}));
      r.emitLog(level: LogSpyLevel.debug, parts: ['quiet'], source: LogSpySource.api);
      expect(r.store.logs, isEmpty);
      expect(r.recorder.length, 0);
      expect(r.socket.historyLength, 1);
    });

    test('strings are cleaned of colour codes in the text', () {
      final r = LogSpyRuntime.forTest(_config);
      r.emitLog(level: LogSpyLevel.log, parts: ['\x1b[31mred\x1b[0m'], source: LogSpySource.print);
      expect(r.store.logs.single.text, 'red');
    });

    test('a part whose toString throws does not lose the line', () {
      final r = LogSpyRuntime.forTest(_config);
      r.emitLog(level: LogSpyLevel.log, parts: [_Throws()], source: LogSpySource.api);
      expect(r.store.logs.single.text, '<_Throws>');
    });

    test('LogSpy.log goes through the active runtime and adds data', () {
      final r = LogSpyRuntime.forTest(_config, activate: true);
      LogSpy.log('msg', level: LogSpyLevel.info, data: {'k': 1}, tag: 'tg');
      expect(r.store.logs.single.text, 'msg {k: 1}');
      expect(r.store.logs.single.source, LogSpySource.api);
    });

    test('LogSpy.pause and resume toggle capture', () {
      final r = LogSpyRuntime.forTest(_config, activate: true);
      LogSpy.pause();
      LogSpy.log('hidden');
      LogSpy.resume();
      LogSpy.log('shown');
      expect(r.store.logs.map((e) => e.text), ['shown']);
    });

    test('LogSpy.log does nothing when off', () {
      expect(() => LogSpy.log('x'), returnsNormally);
    });
  });

  group('emitNetwork', () {
    test('bumps the revision, upserts and records finished calls', () {
      final r = LogSpyRuntime.forTest(_config);
      final open = _entry('a', readyState: 1);
      r.emitNetwork(open);
      expect(open.revision, 1);
      expect(r.store.requests, hasLength(1));
      expect(r.recorder.length, 0);
      open.readyState = 4;
      r.emitNetwork(open);
      expect(open.revision, 2);
      expect(r.store.requests, hasLength(1));
      expect(r.recorder.length, 1);
      expect(r.socket.historyLength, 2);
    });

    test('keepLogs false skips the recording', () async {
      final r = LogSpyRuntime.forTest(_config);
      await r.store.updateSettings(const LogSpySettings(keepLogs: false));
      r.emitNetwork(_entry('a'));
      expect(r.recorder.length, 0);
      expect(r.socket.historyLength, 1);
    });
  });

  group('emitRoute', () {
    test('records the step and follows the page, also while paused', () {
      final r = LogSpyRuntime.forTest(_config);
      final step = LogSpyRouteEntry(
          time: DateTime(2024), operation: 'push', kind: 'page', name: 'Home', address: '/home');
      r.emitRoute(step, page: '/home');
      expect(r.currentRoute, '/home');
      r.emitRoute(step);
      expect(r.currentRoute, '/home');
      expect(r.store.routes, hasLength(2));
      expect(r.socket.historyLength, 2);

      r.paused = true;
      r.emitRoute(step, page: '/card');
      expect(r.currentRoute, '/card');
      expect(r.store.routes, hasLength(2));
      expect(r.socket.historyLength, 2);
    });
  });

  group('panel requests', () {
    test('device name has os, version and the logspy version', () {
      expect(buildDeviceName(null), matches(RegExp(r'^\S+/\S+ logspy/\S+$')));
    });
  });

  group('RecentLines', () {
    test('take forgets what it returns', () {
      final lines = RecentLines()..add('a');
      expect(lines.take('a'), isTrue);
      expect(lines.take('a'), isFalse);
      expect(lines.take('b'), isFalse);
    });

    test('duplicates are taken one at a time', () {
      final lines = RecentLines()
        ..add('a')
        ..add('a');
      expect(lines.take('a'), isTrue);
      expect(lines.take('a'), isTrue);
      expect(lines.take('a'), isFalse);
    });

    test('above maxSize the oldest are dropped, never the newest', () {
      final lines = RecentLines(maxSize: 2 * 33)
        ..add('1')
        ..add('2')
        ..add('3');
      expect(lines.take('1'), isFalse);
      expect(lines.take('3'), isTrue);
      lines.add('x' * 1000);
      expect(lines.take('2'), isFalse);
      expect(lines.take('x' * 1000), isTrue);
    });

    test('several lines are taken together or not at all', () {
      final lines = RecentLines()
        ..add('a')
        ..add('b')
        ..add('b');
      expect(lines.take('a\nc'), isFalse);
      expect(lines.take('a\na'), isFalse);
      expect(lines.take('b\na\nb'), isTrue);
      expect(lines.take('a'), isFalse);
      expect(lines.take('b'), isFalse);
    });

    test('lines stay while the ones before them keep coming', () {
      var now = DateTime(2026);
      final lines = RecentLines(now: () => now)..add('never printed');
      now = now.add(const Duration(seconds: 1));
      ['1', '2', '3', '4'].forEach(lines.add);
      for (final line in ['1', '2', '3']) {
        now = now.add(const Duration(seconds: 9));
        expect(lines.take(line), isTrue, reason: line);
      }
      expect(lines.take('never printed'), isFalse);
      now = now.add(const Duration(seconds: 11));
      expect(lines.take('4'), isFalse);
    });

    test('expired lines are forgotten', () async {
      final lines = RecentLines(ttl: const Duration(milliseconds: 30))..add('a');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(lines.take('a'), isFalse);
      lines.add('b');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(lines.containedIn('xx b xx'), isFalse);
    });

    test('containedIn does not consume and ignores empty lines', () {
      final lines = RecentLines()
        ..add('needle')
        ..add('');
      expect(lines.containedIn('hay needle hay'), isTrue);
      expect(lines.containedIn('hay needle hay'), isTrue);
      expect(lines.containedIn('nothing here'), isFalse);
      expect(RecentLines().containedIn('x'), isFalse);
    });
  });
}

class _Throws {
  @override
  String toString() => throw StateError('x');
}
