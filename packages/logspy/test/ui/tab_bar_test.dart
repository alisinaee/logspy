// In a narrow window the tabs and the filters need more room than there is.
import 'dart:ui' show PointerDeviceKind;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/model/entries.dart';

import 'ui_harness.dart';

bool _inView(WidgetTester tester, String text, double width) {
  final rect = tester.getRect(find.text(text));
  return rect.left >= 0 && rect.right <= width;
}

void main() {
  testWidgets('the tabs can be dragged with a mouse', (tester) async {
    screen(tester, const Size(380, 700));
    final runtime = uiRuntime();
    await tester.pumpWidget(overlayApp(runtime));
    await openViewer(tester, runtime);
    expect(_inView(tester, 'System', 380), isFalse);
    await tester.drag(
      find.text('Network'),
      const Offset(-600, 0),
      kind: PointerDeviceKind.mouse,
    );
    await settle(tester);
    expect(_inView(tester, 'System', 380), isTrue);
    await tester.tap(find.text('System'), kind: PointerDeviceKind.mouse);
    await settle(tester);
    expect(find.text('LOGSPY messages'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('a tab comes into view when it is chosen', (tester) async {
    screen(tester, const Size(380, 700));
    final runtime = uiRuntime();
    await tester.pumpWidget(overlayApp(runtime));
    await openViewer(tester, runtime);
    // One after the other, each by what is visible of it.
    for (final name in ['Network', 'Routes', 'Errors', 'Storage', 'System']) {
      final left = tester.getTopLeft(find.text(name));
      expect(left.dx, lessThan(370), reason: name);
      await tester.tapAt(left + const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(_inView(tester, name, 380), isTrue, reason: name);
    }
    await finish(tester);
  });

  testWidgets('the filters too', (tester) async {
    screen(tester, const Size(300, 700));
    final runtime = uiRuntime();
    runtime.store.addLog(LogSpyLogEntry(
      id: 'l',
      time: DateTime(2026),
      level: LogSpyLevel.info,
      text: 'one line',
      source: LogSpySource.api,
    ));
    await tester.pumpWidget(overlayApp(runtime));
    await openViewer(tester, runtime);
    expect(_inView(tester, 'Error', 300), isFalse);
    await tester.drag(find.text('Log'), const Offset(-600, 0), kind: PointerDeviceKind.mouse);
    await settle(tester);
    expect(_inView(tester, 'Error', 300), isTrue);
    await tester.tap(find.text('Error'), kind: PointerDeviceKind.mouse);
    await settle(tester);
    expect(find.text('one line'), findsNothing);
    await finish(tester);
  });

  testWidgets('the numbers tell where the matches of a search are', (tester) async {
    screen(tester, const Size(900, 800));
    final runtime = uiRuntime();
    await tester.pumpWidget(overlayApp(runtime));
    fill(runtime);
    await openViewer(tester, runtime);
    String? number(String tab) {
      final row = find.ancestor(of: find.text(tab), matching: find.byType(Row)).first;
      final texts = tester.widgetList<Text>(find.descendant(of: row, matching: find.byType(Text)));
      return texts.length == 1 ? null : texts.last.data;
    }

    expect([number('Console'), number('Network'), number('Routes')], ['5', '1', '1']);
    await tester.enterText(find.byType(TextField), 'v1/products');
    await settle(tester);
    expect(find.textContaining('Nothing matches'), findsOneWidget);
    expect([number('Console'), number('Network'), number('Routes')], ['0', '1', '0']);

    // As many as the list then shows.
    await tester.tap(find.text('Network'));
    await settle(tester);
    await tester.tap(find.text('Pending'));
    await settle(tester);
    expect(number('Network'), '0');
    await tester.tap(find.byTooltip('Clear search'));
    await settle(tester);
    expect([number('Console'), number('Network'), number('Routes')], ['5', '1', '1']);
    expect(number('System'), isNull);
    await finish(tester);
  });

  testWidgets('a page of the app around a LogSpyViewer does not move', (tester) async {
    screen(tester, const Size(380, 400));
    uiRuntime();
    final page = ScrollController();
    addTearDown(page.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ListView(
          controller: page,
          children: const [
            SizedBox(height: 300, child: Text('Above')),
            SizedBox(height: 500, child: LogSpyViewer()),
            SizedBox(height: 900),
          ],
        ),
      ),
    ));
    await settle(tester);
    page.jumpTo(200);
    await settle(tester);
    await tester.tap(find.text('Network'));
    await tester.pumpAndSettle();
    expect(page.offset, 200);
    await finish(tester);
  });
}
