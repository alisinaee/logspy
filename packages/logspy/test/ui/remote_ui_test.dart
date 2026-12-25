// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/ui/overlay.dart';
import 'package:logspy/src/ui/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

LogSpyRuntime _runtime() =>
    LogSpyRuntime.forTest(const LogSpyConfig(enabled: true, server: 'localhost:1'));

final _button = find.byKey(const ValueKey('logspy-button'));

Future<void> _start(WidgetTester tester, LogSpyRuntime runtime) async {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    builder: (context, child) => LogSpyOverlay(runtime: runtime, child: child!),
    home: const Scaffold(body: Text('The app')),
  ));
  await tester.pump();
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
}

Future<void> _finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 4));
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(_button);
  await _settle(tester);
}

Future<void> _close(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Close'));
  await _settle(tester);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the sheet switch turns tracking off and on', (tester) async {
    final runtime = _runtime();
    await _start(tester, runtime);
    await _open(tester);
    expect(find.text('Track this device'), findsOneWidget);
    await tester.tap(find.text('Track this device'));
    await _settle(tester);
    expect(runtime.tracking.value, isFalse);
    await _close(tester);
    expect(find.bySemanticsLabel(RegExp('tracking off')), findsOneWidget);
    await _open(tester);
    await tester.tap(find.text('Track this device'));
    await _settle(tester);
    expect(runtime.tracking.value, isTrue);
    await _close(tester);
    expect(find.bySemanticsLabel(RegExp('tracking off')), findsNothing);
    await _finish(tester);
  });

  testWidgets('the sheet says when the app paused capture', (tester) async {
    final runtime = _runtime()..paused = true;
    await _start(tester, runtime);
    await _open(tester);
    expect(find.text('The app has paused capture on this screen.'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('recording: start, clock, save and cancel', (tester) async {
    final runtime = _runtime();
    await _start(tester, runtime);
    await _open(tester);
    await tester.tap(find.text('Start recording'));
    await _settle(tester);
    expect(find.text('00:00'), findsOneWidget);
    expect(find.byType(LsElapsed), findsOneWidget);
    expect(find.byKey(const ValueKey('logspy-recording-dot')), findsOneWidget);
    expect(find.byKey(const ValueKey('logspy-button-recording')), findsOneWidget);
    expect(find.textContaining('Upload logs'), findsNothing);
    await _close(tester);
    expect(find.bySemanticsLabel(RegExp(', recording')), findsOneWidget);
    await _open(tester);

    await tester.tap(find.text('Save recording'));
    await _settle(tester);
    expect(find.text('Upload'), findsOneWidget);
    // The clock left with the sheet; its timer must not stay.
    expect(find.byType(LsElapsed), findsNothing);
    await tester.tap(find.byTooltip('Close'));
    await _settle(tester);

    await _open(tester);
    await tester.tap(find.text('Cancel'));
    await _settle(tester);
    expect(runtime.recorder.startedAt, isNull);
    expect(find.text('Start recording'), findsOneWidget);
    expect(find.byKey(const ValueKey('logspy-button-recording')), findsNothing);
    await _finish(tester);
  });

  testWidgets('actions run from the sheet and toast the result', (tester) async {
    final runtime = _runtime();
    runtime.actions.add('Add to cart', () => 'two items');
    runtime.actions.add('Break', () => throw StateError('no'));
    await _start(tester, runtime);
    await _open(tester);
    expect(find.text('Actions'), findsOneWidget);
    await tester.ensureVisible(find.text('Add to cart'));
    await tester.tap(find.text('Add to cart'));
    await _settle(tester);
    expect(find.text('Add to cart: two items'), findsOneWidget);
    await tester.ensureVisible(find.text('Break'));
    await tester.tap(find.text('Break'));
    await _settle(tester);
    expect(find.text('Break failed: Bad state: no'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('no Actions heading without actions', (tester) async {
    await _start(tester, _runtime());
    await _open(tester);
    expect(find.text('Actions'), findsNothing);
    await _finish(tester);
  });

  testWidgets('the viewer shows a banner while tracking is off', (tester) async {
    final runtime = _runtime()..setTracking(false);
    await _start(tester, runtime);
    runtime.openViewerRequests.value++;
    await _settle(tester);
    expect(find.text('Tracking is off'), findsOneWidget);
    await tester.tap(find.text('Start'));
    await _settle(tester);
    expect(runtime.tracking.value, isTrue);
    expect(find.text('Tracking is off'), findsNothing);
    await _finish(tester);
  });

  testWidgets('a change made during a build is safe', (tester) async {
    final runtime = _runtime();
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => LogSpyOverlay(runtime: runtime, child: child!),
      home: Builder(builder: (context) {
        runtime.setTracking(false);
        runtime.actions.add('A', () => null);
        return const SizedBox.shrink();
      }),
    ));
    await _settle(tester);
    expect(tester.takeException(), isNull);
    await _finish(tester);
  });
}
