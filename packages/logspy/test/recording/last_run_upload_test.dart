@TestOn('vm')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/recording/last_run.dart';

import '../support/fake_server.dart';
import '../support/memory_store.dart';

void main() {
  tearDown(LogSpyRuntime.reset);

  test('uploads in the recording format, keeps it when the upload fails', () async {
    final server = await FakeServer.start();
    addTearDown(server.close);
    final runtime = LogSpyRuntime.forTest(
      LogSpyConfig(enabled: true, server: server.address, keepLastRun: true),
      activate: true,
    );
    final store = MemoryStore()
      ..slots['current'] = '{"v":1,"startedAt":10}\n'
          '{"type":"console","timestamp":20,"data":{"logType":"error","text":"crash"}}';
    runtime.lastRun = LastRunKeeper(runtime, store);
    await runtime.lastRun!.start();
    runtime.recorder.add('console', {'text': 'this run'});

    await expectLater(LogSpy.uploadLastRun(note: '  '), throwsArgumentError);
    server.uploadStatus = 500;
    await expectLater(LogSpy.uploadLastRun(note: 'why'), throwsStateError);
    expect(LogSpy.lastRun, isNotNull);

    server.uploadStatus = 200;
    final sending = LogSpy.uploadLastRun(note: 'why', title: 'Crash');
    await expectLater(LogSpy.uploadLastRun(note: 'too'), throwsStateError);
    expect(await sending, 1);
    expect(server.uploads, hasLength(2));
    final items = server.uploadedItems(1);
    expect(items, contains('"type":"console"'));
    expect(items, contains('crash'));
    expect(items, isNot(contains('this run')));
    expect(items, contains('"startTime":10,"endTime":20'));
    expect(items, contains('"logTitle":"Crash","remark":"why"'));
    expect(LogSpy.lastRun, isNull);
    expect(await LogSpy.uploadLastRun(note: 'again'), 0);
    expect(store.slots['last'], isNull);
    // The current recording is left alone.
    expect(runtime.recorder.length, 1);
  });
}
