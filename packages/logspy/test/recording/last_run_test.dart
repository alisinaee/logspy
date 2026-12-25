import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/recording/last_run.dart';

import '../support/memory_store.dart';

LogSpyRuntime _on() => LogSpyRuntime.forTest(
      const LogSpyConfig(enabled: true, server: 'srv:1', keepLastRun: true),
      activate: true,
    );

LastRunKeeper _keeper(MemoryStore store, {bool keep = true}) {
  final runtime = LogSpyRuntime.instance ?? _on();
  final keeper = LastRunKeeper(runtime, store, keep: keep);
  runtime.lastRun = keeper;
  return keeper;
}

void _log(LastRunKeeper keeper, int time, [String level = 'log', String text = 'x']) =>
    keeper.add('console', time, jsonEncode({'logType': level, 'text': text}));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(LogSpyRuntime.reset);

  test('off by default, on with the field', () {
    expect(const LogSpyConfig(enabled: true, server: 's').keepLastRun, isFalse);
    expect(LogSpyConfig.fromEnvironment().keepLastRun, isFalse);
    expect(LogSpyConfig.fromEnvironment(keepLastRun: true).keepLastRun, isTrue);
  });

  test('the saved tail becomes the last run at the next start', () async {
    final store = MemoryStore();
    final first = _keeper(store);
    await first.start();
    expect(first.lastRun, isNull);
    _log(first, 1000);
    _log(first, 2000, 'error');
    await first.flush();
    first.dispose();

    final second = _keeper(store);
    await second.start();
    final run = second.lastRun!;
    expect(LogSpy.lastRun, same(run));
    expect(run.itemCount, 2);
    expect(run.endedAt, DateTime.fromMillisecondsSinceEpoch(2000));
    expect(run.endedWithError, isTrue);
    expect(store.slots.keys, ['last']);
    second.dispose();

    // It waits there until discarded or replaced.
    final third = _keeper(store);
    await third.start();
    expect(third.lastRun!.itemCount, 2);
    await LogSpy.discardLastRun();
    expect(LogSpy.lastRun, isNull);
    expect(store.slots, isEmpty);
  });

  test('a run with only device facts does not replace an older one', () async {
    final store = MemoryStore();
    store.slots['last'] = '{"type":"console","timestamp":1,"data":{}}';
    store.slots['current'] = '{"type":"system","timestamp":2,"data":{}}';
    final keeper = _keeper(store);
    await keeper.start();
    expect(keeper.lastRun!.endedAt.millisecondsSinceEpoch, 1);
    expect(keeper.lastRun!.endedWithError, isFalse);
  });

  test('items added before the old file is read do not overwrite it', () async {
    final store = MemoryStore();
    store.slots['current'] = '{"type":"console","timestamp":5,"data":{}}';
    final keeper = _keeper(store);
    _log(keeper, 9);
    await keeper.flush();
    expect(store.writes, 0);
    await keeper.start();
    expect(keeper.lastRun!.endedAt.millisecondsSinceEpoch, 5);
    await keeper.flush();
    expect(store.slots['current'], contains('"timestamp":9'));
  });

  test('corrupt and partial data is dropped quietly', () async {
    final store = MemoryStore();
    store.slots['current'] = '{"v":1,"startedAt":3}\nnot json\n[1]\n{"type":1}\n'
        '{"type":"console","timestamp":4,"data":{"a":1}}\n{"type":"console","timesta';
    final keeper = _keeper(store);
    await keeper.start();
    expect(keeper.lastRun!.itemCount, 1);
    expect(keeper.lastRun!.startedAt.millisecondsSinceEpoch, 3);

    LogSpyRuntime.reset();
    final garbage = MemoryStore()..slots['last'] = '\u0000\u0000garbage';
    final other = _keeper(garbage);
    await other.start();
    expect(other.lastRun, isNull);
    expect(garbage.slots, isEmpty);
  });

  test('the tail is bounded by items and bytes', () async {
    final store = MemoryStore(maxBytes: 4096);
    final keeper = _keeper(store);
    await keeper.start();
    for (var i = 0; i < 2000; i++) {
      _log(keeper, i, 'log', 'é' * 20);
    }
    _log(keeper, 5000, 'log', 'y' * 100000);
    await keeper.flush();
    expect(utf8.encode(store.slots['current']!).length, lessThanOrEqualTo(4096));
    expect(store.slots['current'], contains('"timestamp":1999'));

    final many = MemoryStore();
    final other = _keeper(many);
    await other.start();
    for (var i = 0; i < 2000; i++) {
      _log(other, i);
    }
    await other.flush();
    expect('\n'.allMatches(many.slots['current']!), hasLength(LastRunKeeper.maxItems + 1));
  });

  test('system info outlives the items that are dropped', () async {
    final store = MemoryStore();
    final keeper = _keeper(store);
    await keeper.start();
    keeper.add('system', 1, '{"os":"x"}');
    for (var i = 0; i < 2000; i++) {
      _log(keeper, i);
    }
    await keeper.flush();
    final lines = store.slots['current']!.trim().split('\n');
    expect(lines, hasLength(LastRunKeeper.maxItems + 1));
    expect(lines[1], contains('"type":"system"'));
    expect(lines.last, contains('"timestamp":1999'));

    // It makes room only for an item that needs all of it.
    final small = MemoryStore(maxBytes: 4096);
    final other = _keeper(small);
    await other.start();
    other.add('system', 1, '{"os":"x"}');
    _log(other, 2, 'log', 'y' * 3920);
    await other.flush();
    expect(utf8.encode(small.slots['current']!).length, lessThanOrEqualTo(4096));
    expect(small.slots['current'], contains('"timestamp":2'));
  });

  test('writes soon after an error, else at most every 5 seconds', () {
    fakeAsync((async) {
      final store = MemoryStore();
      final keeper = _keeper(store);
      keeper.start();
      async.flushMicrotasks();
      for (var i = 0; i < 100; i++) {
        _log(keeper, i);
        async.elapse(const Duration(milliseconds: 100));
      }
      expect(store.writes, 2);
      async.elapse(const Duration(minutes: 1));
      expect(store.writes, 2, reason: 'nothing changed');
      _log(keeper, 200);
      _log(keeper, 201, 'error');
      async.elapse(LastRunKeeper.errorDelay);
      expect(store.writes, 3);
      keeper.dispose();
    });
  });

  testWidgets('writes when the app goes to the background', (tester) async {
    final store = MemoryStore();
    final keeper = _keeper(store);
    await keeper.start();
    _log(keeper, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(store.writes, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    keeper.dispose();
  });

  test('a failing store never throws', () async {
    final store = MemoryStore()..failWrites = true;
    final keeper = _keeper(store);
    await keeper.start();
    _log(keeper, 1);
    await expectLater(keeper.flush(), completes);
  });

  test('turned off: what was kept is deleted and nothing is written', () async {
    final store = MemoryStore();
    store.slots
      ..['current'] = 'a'
      ..['last'] = 'b';
    final keeper = _keeper(store, keep: false);
    _log(keeper, 1, 'error');
    await keeper.start();
    await keeper.flush();
    expect(store.slots, isEmpty);
    expect(store.writes, 0);
    expect(keeper.lastRun, isNull);
  });

  test('the public calls do nothing when LOGSPY is off', () async {
    expect(LogSpy.lastRun, isNull);
    expect(await LogSpy.uploadLastRun(note: 'n'), 0);
    await LogSpy.discardLastRun();
  });
}
