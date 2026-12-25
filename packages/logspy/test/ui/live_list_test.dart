// The lists have the newest entry on top. While someone reads, nothing moves.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/model/entries.dart';
import 'package:logspy/src/model/store.dart';

import 'ui_harness.dart';

void _log(LogSpyRuntime runtime, int from, int to, {LogSpyLevel level = LogSpyLevel.info}) {
  for (var i = from; i < to; i++) {
    runtime.store.addLog(LogSpyLogEntry(
      id: 'l$i',
      time: DateTime(2026),
      level: level,
      text: 'entry $i\nhas a few\nmore\nlines\nthan\nare\nshown $i',
      source: LogSpySource.api,
    ));
  }
}

void _request(LogSpyRuntime runtime, int from, int to) {
  for (var i = from; i < to; i++) {
    runtime.store.upsertRequest(LogSpyNetworkEntry(
      id: 'r$i',
      method: 'GET',
      url: Uri.parse('https://api.test/entry $i'),
      startTime: DateTime(2026),
      source: 'dio',
    )
      ..readyState = 4
      ..status = 200);
  }
}

void _route(LogSpyRuntime runtime, int from, int to) {
  for (var i = from; i < to; i++) {
    runtime.store.addRoute(LogSpyRouteEntry(
      time: DateTime(2026),
      operation: 'push',
      kind: 'page',
      name: 'entry $i',
    ));
  }
}

Finder _entry(int i) => find.textContaining(RegExp('entry(%20| )$i(\$|\n)'));

final _list = find.descendant(of: viewer, matching: find.byType(ListView));

Future<void> _scroll(WidgetTester tester, double by) async {
  await tester.drag(_list, Offset(0, -by));
  await settle(tester);
}

/// The first entry from the top that is on the screen in full.
int _onTop(WidgetTester tester, int newest) {
  final top = tester.getRect(_list).top;
  for (var i = newest; i >= 0; i--) {
    if (_entry(i).evaluate().isNotEmpty && tester.getRect(_entry(i)).top > top + 60) return i;
  }
  throw StateError('nothing is shown');
}

Future<LogSpyRuntime> _start(WidgetTester tester) async {
  screen(tester);
  final runtime = uiRuntime();
  await tester.pumpWidget(overlayApp(runtime));
  return runtime;
}

Future<void> _tab(WidgetTester tester, String name) async {
  await tester.ensureVisible(find.text(name));
  await tester.tap(find.text(name));
  await settle(tester);
}

void main() {
  for (final (tab, add) in <(String, void Function(LogSpyRuntime, int, int))>[
    ('Console', _log),
    ('Network', _request),
    ('Routes', _route),
    ('Errors', (r, from, to) => _log(r, from, to, level: LogSpyLevel.error)),
  ]) {
    testWidgets('$tab stays where it is scrolled to', (tester) async {
      final runtime = await _start(tester);
      add(runtime, 0, 60);
      await openViewer(tester, runtime);
      await _tab(tester, tab);
      expect(_entry(59), findsOneWidget);

      await _scroll(tester, 900);
      final reading = _onTop(tester, 59);
      expect(reading, lessThan(59));
      final at = tester.getTopLeft(_entry(reading));

      add(runtime, 60, 63);
      await settle(tester);
      expect(tester.getTopLeft(_entry(reading)), at);
      expect(find.text('3 new'), findsOneWidget);
      add(runtime, 63, 72);
      await settle(tester);
      expect(tester.getTopLeft(_entry(reading)), at);
      expect(find.text('12 new'), findsOneWidget);

      await tester.tap(find.text('12 new'));
      await settle(tester);
      expect(_entry(71), findsOneWidget);
      expect(find.textContaining(' new'), findsNothing);
      add(runtime, 72, 73);
      await settle(tester);
      expect(_entry(72), findsOneWidget);
      await finish(tester);
    });
  }

  testWidgets('at the top again, it follows', (tester) async {
    final runtime = await _start(tester);
    _log(runtime, 0, 60);
    await openViewer(tester, runtime);
    await _scroll(tester, 900);
    _log(runtime, 60, 62);
    await settle(tester);
    expect(find.text('2 new'), findsOneWidget);
    await _scroll(tester, -5000);
    expect(_entry(61), findsOneWidget);
    expect(find.text('2 new'), findsNothing);
    _log(runtime, 62, 63);
    await settle(tester);
    expect(_entry(62), findsOneWidget);
    await finish(tester);
  });

  testWidgets('a line that is opened stays open, and where it is', (tester) async {
    final runtime = await _start(tester);
    _log(runtime, 0, 60);
    await openViewer(tester, runtime);
    double height() => tester.getSize(_entry(59)).height;
    final closed = height();
    await tester.tap(_entry(59));
    await settle(tester);
    final open = height();
    expect(open, greaterThan(closed));
    final at = tester.getTopLeft(_entry(59));

    _log(runtime, 60, 61);
    await settle(tester);
    expect(tester.getTopLeft(_entry(59)), at);
    expect(height(), open);
    expect(find.text('1 new'), findsOneWidget);

    // Far away and back.
    await _scroll(tester, 2500);
    expect(_entry(59), findsNothing);
    await _scroll(tester, -2400);
    expect(height(), open);

    await _scroll(tester, -200);
    expect(_entry(60), findsOneWidget);
    expect(height(), open);
    await finish(tester);
  });

  testWidgets('closing the line at the top follows again', (tester) async {
    final runtime = await _start(tester);
    _log(runtime, 0, 3);
    await openViewer(tester, runtime);
    await tester.tap(_entry(2));
    await settle(tester);
    _log(runtime, 3, 4);
    await settle(tester);
    expect(_entry(3), findsNothing);
    await tester.tap(_entry(2));
    await settle(tester);
    expect(_entry(3), findsOneWidget);
    expect(find.text('1 new'), findsNothing);
    await finish(tester);
  });

  testWidgets('nothing moves while lines are being selected', (tester) async {
    final runtime = await _start(tester);
    _log(runtime, 0, 60);
    await openViewer(tester, runtime);
    await tester.longPress(_entry(58));
    await settle(tester);
    final at = tester.getTopLeft(_entry(57));
    _log(runtime, 60, 62);
    await settle(tester);
    expect(tester.getTopLeft(_entry(57)), at);
    await tester.tap(_entry(57));
    await settle(tester);
    expect(find.text('2 selected'), findsOneWidget);
    await tester.tap(find.byTooltip('Cancel selection'));
    await settle(tester);
    expect(_entry(61), findsOneWidget);
    await finish(tester);
  });

  testWidgets('back from a request, the list is where it was', (tester) async {
    final runtime = await _start(tester);
    _request(runtime, 0, 60);
    await openViewer(tester, runtime);
    await _tab(tester, 'Network');
    await _scroll(tester, 1200);
    final reading = _onTop(tester, 59);
    final at = tester.getTopLeft(_entry(reading));
    await tester.tap(_entry(reading));
    await settle(tester);
    expect(find.text('Copy cURL'), findsOneWidget);
    _request(runtime, 60, 64);
    await settle(tester);
    await tester.tap(find.byTooltip('Back to requests'));
    await settle(tester);
    expect(tester.getTopLeft(_entry(reading)), at);
    expect(find.text('4 new'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('each tab has a place of its own, and a search starts at the top', (tester) async {
    final runtime = await _start(tester);
    _log(runtime, 0, 60);
    _log(runtime, 100, 140, level: LogSpyLevel.error);
    await openViewer(tester, runtime);
    await _scroll(tester, 900);
    final reading = _onTop(tester, 139);
    final at = tester.getTopLeft(_entry(reading));
    await _tab(tester, 'Errors');
    expect(_entry(139), findsOneWidget);
    await _tab(tester, 'Console');
    expect(tester.getTopLeft(_entry(reading)), at);

    await tester.enterText(find.descendant(of: viewer, matching: find.byType(TextField)), 'entry');
    await settle(tester);
    expect(_entry(139), findsOneWidget);
    await _scroll(tester, 900);
    expect(_entry(139), findsNothing);
    await tester.tap(find.text('Info'));
    await settle(tester);
    expect(_entry(59), findsOneWidget);
    await finish(tester);
  });

  testWidgets('when all of it has been dropped, it starts at the top', (tester) async {
    final runtime = await _start(tester);
    _log(runtime, 0, 60);
    await openViewer(tester, runtime);
    await _scroll(tester, 900);
    _log(runtime, 60, 100 + LogSpyStore.maxLogs);
    await settle(tester);
    await settle(tester);
    expect(_entry(99 + LogSpyStore.maxLogs), findsOneWidget);
    expect(find.textContaining(' new'), findsNothing);

    await _scroll(tester, 900);
    await tester.tap(find.byTooltip('Clear all logs'));
    await settle(tester);
    _log(runtime, 0, 60);
    await settle(tester);
    expect(_entry(59), findsOneWidget);
    await finish(tester);
  });
}
