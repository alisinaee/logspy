import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/integration.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy_talker/logspy_talker.dart';
import 'package:talker/talker.dart';

class _Observer extends TalkerObserver {
  final List<TalkerData> logs = [];
  @override
  void onLog(TalkerData log) => logs.add(log);
}

LogSpyRuntime _on() => LogSpyRuntime.forTest(
      const LogSpyConfig(enabled: true, server: 'localhost:1'),
      activate: true,
    );

Talker _talker([TalkerObserver? observer]) => Talker(
      observer: observer,
      settings: TalkerSettings(useConsoleLogs: false),
    );

Future<void> _pump() => Future<void>.delayed(Duration.zero);

void main() {
  tearDown(LogSpyRuntime.reset);

  test('forwards info, error and handled exceptions', () async {
    final runtime = _on();
    final talker = _talker();
    LogSpyTalker.attach(talker);

    talker.info('hello');
    talker.error('boom', Exception('x'));
    talker.handle(Exception('y'), StackTrace.current);
    await _pump();

    final logs = runtime.store.logs;
    expect(logs, hasLength(3));
    expect(logs[0].level, LogSpyLevel.info);
    expect(logs[0].tag, 'info');
    expect(logs[1].level, LogSpyLevel.error);
    expect(logs[1].tag, 'error');
    expect(logs[2].level, LogSpyLevel.error);
    expect(logs[2].tag, 'exception');
  });

  test('detach stops forwarding', () async {
    final runtime = _on();
    final talker = _talker();
    final link = LogSpyTalker.attach(talker);
    talker.info('one');
    await _pump();
    link.detach();
    talker.info('two');
    await _pump();
    expect(runtime.store.logs, hasLength(1));
  });

  test('attach twice returns the same link', () {
    _on();
    final talker = _talker();
    expect(LogSpyTalker.attach(talker), same(LogSpyTalker.attach(talker)));
  });

  test('the app observer still receives events', () async {
    final runtime = _on();
    final observer = _Observer();
    final talker = _talker(observer);
    LogSpyTalker.attach(talker);
    talker.warning('careful');
    await _pump();
    expect(observer.logs, hasLength(1));
    expect(runtime.store.logs.single.level, LogSpyLevel.warn);
  });

  test('does nothing when LOGSPY is off', () async {
    final talker = _talker();
    final link = LogSpyTalker.attach(talker);
    talker.info('quiet');
    await _pump();
    expect(LogSpyIntegration.isActive, isFalse);
    link.detach();
  });

  test('the line Talker prints to the console is not recorded a second time', () async {
    final runtime = _on();
    final printed = <String>[];
    await runZoned(
      () async {
        final talker = Talker();
        LogSpyTalker.attach(talker);
        talker.info('only once please');
        talker.handle(StateError('boom once'), StackTrace.current);
        await Future<void>.delayed(const Duration(milliseconds: 300));
      },
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) {
          printed.add(line);
          runtime.console.zoneSpecification.print!(self, parent, zone, line);
        },
      ),
    );
    expect(printed.join('\n'), contains('only once please'), reason: 'Talker printed');
    final texts = runtime.store.logs.map((l) => l.text).toList();
    expect(texts.where((t) => t.contains('only once please')), hasLength(1),
        reason: texts.join('\n---\n'));
    expect(texts.where((t) => t.contains('boom once')), hasLength(1),
        reason: texts.join('\n---\n'));
  });

  test('a token and a password do not get through Talker', () async {
    const jwt = 'eyJhbGciOiJGQUtFIn0.eyJzdWIiOiJmYWtlLXVzZXIifQ.ZmFrZS1zaWduYXR1cmU';
    final runtime = _on();
    final talker = _talker();
    LogSpyTalker.attach(talker);

    talker.info('password=Fak3Pa55word $jwt');
    talker.handle(Exception('token $jwt'), StackTrace.fromString('#0 f password=Fak3Pa55word'));
    await _pump();

    final all = runtime.store.logs.map((l) => '${l.text} ${l.tag} ${l.stackTrace}').join();
    expect(runtime.store.logs, hasLength(2));
    expect(all, isNot(contains('Fak3Pa55word')));
    expect(all, isNot(contains('eyJ')));
  });
}
