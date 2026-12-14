// Talks to a real PageSpy/LOGSPY server. Skipped unless LOGSPY_E2E_SERVER is
// set, for example:
//   LOGSPY_E2E_SERVER=localhost:6752 flutter test test/live
@Tags(['live'])
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/model/entries.dart';
import 'package:web_socket_channel/io.dart';

final String? server = Platform.environment['LOGSPY_E2E_SERVER'];

void main() {
  setUpAll(() => HttpOverrides.global = null);
  tearDown(LogSpyRuntime.reset);

  test(
    'a debugger joining sees client info, history, system and atom details',
    () async {
      final runtime = LogSpyRuntime.forTest(
        LogSpyConfig(enabled: true, server: server!, project: 'logspy-e2e', title: 'live test'),
        activate: true,
      );
      runtime.socket.start('macos/15.2 logspy/${LogSpy.version}');
      await _until(() => runtime.socket.state.value == LogSpyConnection.online);
      final address = runtime.socket.room!.address;

      // Logged before any debugger is there: must arrive through the flush.
      runtime.emitLog(
        level: LogSpyLevel.info,
        parts: [
          'hello from the device',
          {
            'user': 42,
            'tags': ['a', 'b']
          }
        ],
        source: LogSpySource.api,
      );

      // The room shows up in the list with the LOGSPY device name.
      final list = jsonDecode(
        (await http.get(Uri.parse('http://$server/api/v1/room/list'))).body,
      ) as Map<String, Object?>;
      final rooms = (list['data']! as List).cast<Map<String, Object?>>();
      final room = rooms.firstWhere((r) => r['address'] == address);
      expect(room['name'], contains('logspy/'));
      expect(room['group'], 'logspy-e2e');

      // Join as the panel does.
      final debugger = IOWebSocketChannel.connect(Uri.parse(
        'ws://$server/api/v1/ws/room/join?address=$address&name=debugger&userId=Debugger&forceCreate=false',
      ));
      final frames = <Map<String, Object?>>[];
      Map<String, Object?>? self;
      Map<String, Object?>? client;
      final sub = debugger.stream.listen((raw) {
        final frame = jsonDecode(raw as String) as Map<String, Object?>;
        frames.add(frame);
        if (frame['type'] == 'connect') {
          final content = frame['content']! as Map<String, Object?>;
          self = (content['selfConnection']! as Map).cast<String, Object?>();
          client = (content['roomConnections']! as List)
              .cast<Map<String, Object?>>()
              .firstWhere((c) => c['userId'] == 'Client');
        }
      });
      void unicast(String type, Object? data) => debugger.sink.add(jsonEncode({
            'type': 'message',
            'content': {
              'data': {'type': type, 'data': data},
              'from': self,
              'to': client,
            },
          }));
      Iterable<Map<String, Object?>> messages(String type) => frames
          .where((f) => f['type'] == 'broadcast' || f['type'] == 'message')
          .map((f) => ((f['content']! as Map)['data']! as Map).cast<String, Object?>())
          .where((m) => m['type'] == type);

      await _until(() => client != null);
      unicast('debugger-online', {'latestId': ''});
      unicast('refresh', 'system');

      await _until(() => messages('client-info').isNotEmpty);
      final info = messages('client-info').first['data']! as Map;
      expect(info['sdk'], 'logspy');

      await _until(() => messages('console').isNotEmpty);
      final console = messages('console').first['data']! as Map;
      expect(console['logType'], 'info');
      final logs = (console['logs']! as List).cast<Map<String, Object?>>();
      expect(logs.first['value'], 'hello from the device');
      expect(logs[1]['type'], 'atom');

      await _until(() => messages('system').isNotEmpty);
      final system = messages('system').first['data']! as Map;
      expect((system['system']! as Map)['ua'], contains('logspy/'));

      final atomId = logs[1]['__atomId']! as String;
      unicast('atom-detail', atomId);
      await _until(() => messages('atom-detail-$atomId').isNotEmpty);
      final detail = messages('atom-detail-$atomId').first['data']! as Map;
      expect((detail['user']! as Map)['value'], 42);

      // Live messages arrive too.
      runtime.emitLog(level: LogSpyLevel.error, parts: ['live error'], source: LogSpySource.api);
      await _until(() => messages('console').any((m) => (m['data']! as Map)['logType'] == 'error'));

      await sub.cancel();
      await debugger.sink.close();
      runtime.socket.stop();
    },
    skip: server == null ? 'Set LOGSPY_E2E_SERVER=host:port to run.' : false,
    timeout: const Timeout(Duration(seconds: 40)),
  );
}

Future<void> _until(bool Function() done, {Duration timeout = const Duration(seconds: 10)}) async {
  final end = DateTime.now().add(timeout);
  while (!done()) {
    if (DateTime.now().isAfter(end)) throw TimeoutException('condition not met');
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}
