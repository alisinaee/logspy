// Needs a Talker with `TimeFormat`, which 4.0.0 does not have.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy_talker/logspy_talker.dart';
import 'package:talker/talker.dart';

void main() {
  tearDown(LogSpyRuntime.reset);

  test('a printed copy with another time format is not recorded a second time', () async {
    final runtime = LogSpyRuntime.forTest(
      const LogSpyConfig(enabled: true, server: 'localhost:1'),
      activate: true,
    );
    await runZoned(
      () async {
        final talker = Talker(
          settings: TalkerSettings(timeFormat: TimeFormat.yearMonthDayAndTime),
        );
        LogSpyTalker.attach(talker);
        talker.info('dated once');
        await Future<void>.delayed(const Duration(milliseconds: 300));
      },
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) =>
            runtime.console.zoneSpecification.print!(self, parent, zone, line),
      ),
    );
    final texts = runtime.store.logs.map((l) => l.text).toList();
    expect(texts, hasLength(1), reason: texts.join('\n---\n'));
  });
}
