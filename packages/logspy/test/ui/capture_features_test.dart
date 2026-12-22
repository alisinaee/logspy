// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/capture/network/websocket_channel.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/recording/last_run.dart';
import 'package:logspy/src/ui/overlay.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/memory_store.dart';
import '../transport/fake_channel.dart';

Future<LogSpyRuntime> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final runtime = LogSpyRuntime.forTest(
    const LogSpyConfig(enabled: true, server: 'localhost:1', keepLastRun: true),
    activate: true,
  );
  await tester.pumpWidget(MaterialApp(
    builder: (context, child) => LogSpyOverlay(runtime: runtime, child: child!),
    home: const Scaffold(body: SizedBox()),
  ));
  return runtime;
}

Future<void> _finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 10));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(LogSpyRuntime.reset);

  testWidgets('the sheet offers the last run only when there is one', (tester) async {
    final runtime = await _pump(tester);
    final store = MemoryStore()..slots['last'] = '{"type":"console","timestamp":1,"data":{}}';
    final keeper = LastRunKeeper(runtime, store);
    runtime.lastRun = keeper;
    await tester.tap(find.byKey(const ValueKey('logspy-button')));
    await tester.pump();
    expect(find.text('Logs from the last run'), findsNothing);
    await keeper.start();
    await tester.pump();
    expect(find.text('Logs from the last run'), findsOneWidget);
    expect(find.text('Upload'), findsOneWidget);
    await tester.ensureVisible(find.text('Discard'));
    await tester.tap(find.text('Discard'));
    await tester.pump();
    expect(find.text('Logs from the last run'), findsNothing);
    expect(store.slots, isEmpty);
    keeper.dispose();
    await _finish(tester);
  });

  testWidgets('the Network tab has HAR download and lists socket messages', (tester) async {
    final runtime = await _pump(tester);
    final url = Uri.parse('wss://a.test/live');
    LogSpyWebSocketChannel(FakeChannel(), url: url).sink.add('hello socket');
    runtime.openViewerRequests.value++;
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byTooltip('Download HAR'), findsNothing);
    await tester.tap(find.text('Network'));
    await tester.pump();
    expect(find.byTooltip('Download HAR'), findsOneWidget);
    await tester.tap(find.text('/live'));
    await tester.pump();
    expect(find.text('hello socket'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _finish(tester);
  });
}
