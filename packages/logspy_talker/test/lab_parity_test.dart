/// The LOGSPY Lab's Talker line in console-talker, logged with a real Talker,
/// against what the Lab says. The inputs and answers come from
/// `packages/logspy_mcp/test/lab_parity.json`.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy_talker/logspy_talker.dart';
import 'package:talker/talker.dart';

typedef _Json = Map<String, Object?>;

const _id = 'console-talker';

void main() {
  final golden = jsonDecode(File('../logspy_mcp/test/lab_parity.json').readAsStringSync()) as _Json;
  final scenario = (golden['scenarios']! as _Json)[_id]! as _Json;
  final actions = (scenario['actions']! as List<Object?>).cast<_Json>();
  final index = actions.indexWhere((a) => a['source'] == 'talker');

  tearDown(LogSpyRuntime.reset);

  for (final c in (golden['cases']! as List<Object?>).cast<_Json>()) {
    final expected = (c['results']! as _Json)[_id] as _Json?;
    if (expected == null) continue;
    test('${c['name']}: Talker', () async {
      final runtime = LogSpyRuntime.forTest(
        const LogSpyConfig(enabled: true, server: 'srv:1'),
        activate: true,
      );
      runtime.applySettings(
        LogSpyRemoteSettings.fromJson({'version': 1, 'settings': c['settings']})!,
      );
      // Talker's title is the tag the Lab's line has.
      final talker = Talker(
        settings: TalkerSettings(useConsoleLogs: false, titles: {TalkerKey.info: 'auth'}),
      );
      LogSpyTalker.attach(talker);
      final parts = (actions[index]['parts']! as List<Object?>).cast<String>();
      // A Talker message is one text, so the Lab's arguments are joined.
      talker.info(parts.join(' '));
      await Future<void>.delayed(const Duration(milliseconds: 10));

      final logs = [
        for (final frame in runtime.socket.history)
          if ((frame['content']! as _Json)['data'] case final _Json m when m['type'] == 'console')
            ((m['data']! as _Json)['logs']! as List<Object?>)
                .map((a) => (a! as _Json)['value'])
                .join(' '),
      ];
      final all = [
        for (final run in (expected['items']! as List<Object?>).cast<List<Object?>>())
          for (var i = 0; i < (run[0]! as int); i++) run[1]! as _Json,
      ];
      expect(logs.isNotEmpty, all[index]['sent']);
      final wire = logs.join('\n');
      expect(wire.startsWith('[auth]'), isTrue);
      // The same bytes as the Lab's line, with a space after the tag and
      // between the joined arguments.
      final bytes = (all[index]['bytes']! as List<Object?>).single! as int;
      expect(utf8.encode(wire).length, bytes + parts.length);
      // The secrets of this line only.
      final line = parts.join(' ');
      final secrets = expected['secrets']! as _Json;
      for (final secret in (scenario['secrets']! as List<Object?>).cast<_Json>()) {
        final value = secret['value']! as String;
        if (!line.contains(value)) continue;
        expect(
          wire.contains(value),
          secrets[secret['id']] == 'visible',
          reason: '${secret['id']}',
        );
      }
    });
  }
}
