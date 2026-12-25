// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/model/entries.dart';
import 'package:logspy/src/ui/embedded_viewer.dart';

import 'ui_harness.dart';

final _undo = find.widgetWithText(TextButton, 'Undo');
final _clear = find.byTooltip('Clear all logs');

void _log(LogSpyRuntime runtime, String text) => runtime.store.addLog(LogSpyLogEntry(
      id: text,
      time: DateTime(2026),
      level: LogSpyLevel.log,
      text: text,
      source: LogSpySource.api,
    ));

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await settle(tester);
}

Future<LogSpyRuntime> _start(WidgetTester tester) async {
  screen(tester);
  final runtime = uiRuntime();
  await tester.pumpWidget(overlayApp(runtime));
  _log(runtime, 'kept line');
  await openViewer(tester, runtime);
  return runtime;
}

void main() {
  testWidgets('Clear all logs shows Undo and restores entries', (tester) async {
    screen(tester);
    final runtime = uiRuntime();
    fill(runtime);
    await tester.pumpWidget(overlayApp(runtime));
    await openViewer(tester, runtime);

    expect(runtime.store.logs, isNotEmpty);
    await tester.tap(find.byTooltip('Clear all logs'));
    await settle(tester);

    expect(runtime.store.logs, isEmpty);
    expect(runtime.store.requests, isEmpty);
    expect(runtime.store.routes, isEmpty);
    expect(find.text('All logs cleared'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await settle(tester);

    expect(runtime.store.logs, hasLength(5));
    expect(runtime.store.requests, hasLength(1));
    expect(runtime.store.routes, hasLength(1));
    expect(find.text('All logs cleared'), findsNothing);

    await finish(tester);
  });

  testWidgets('clearing again does not lose what Undo had', (tester) async {
    final runtime = await _start(tester);
    await _tap(tester, _clear);
    await _tap(tester, _clear);
    expect(_undo, findsOneWidget);
    _log(runtime, 'second');
    await settle(tester);
    await _tap(tester, _clear);
    await _tap(tester, _undo);
    expect(runtime.store.logs.map((e) => e.text), ['kept line', 'second']);
    await finish(tester);
  });

  testWidgets('Undo is reached with Tab and read by a screen reader', (tester) async {
    final semantics = tester.ensureSemantics();
    final runtime = await _start(tester);
    await _tap(tester, _clear);
    // isSemantics is not in the lowest Flutter.
    // ignore: deprecated_member_use
    expect(tester.getSemantics(_undo), containsSemantics(isButton: true, label: 'Undo'));
    final message = tester.getSemantics(find.text('All logs cleared'));
    // ignore: deprecated_member_use
    expect(message, containsSemantics(isLiveRegion: true));

    var reached = false;
    for (var i = 0; i < 30 && !reached; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      reached = Focus.of(tester.element(find.text('Undo'))).hasPrimaryFocus;
    }
    expect(reached, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(runtime.store.logs, hasLength(1));
    semantics.dispose();
    await finish(tester);
  });

  testWidgets('Undo works in a LogSpyViewer', (tester) async {
    screen(tester);
    final runtime = uiRuntime();
    await tester.pumpWidget(overlayApp(runtime, home: const Scaffold(body: LogSpyViewer())));
    _log(runtime, 'kept line');
    await settle(tester);
    await _tap(tester, _clear);
    await _tap(tester, _undo);
    expect(find.text('kept line'), findsOneWidget);
    await finish(tester);
  });
}
