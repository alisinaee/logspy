// While LOGSPY is open the keyboard is LOGSPY's. After that it is the app's
// again.
import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/ui/widgets.dart';

import 'ui_harness.dart';

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await settle(tester);
  expect(tester.takeException(), isNull);
}

bool get _focusIsInLogSpy =>
    FocusManager.instance.primaryFocus!.context!.findAncestorWidgetOfExactType<LogSpyScope>() !=
    null;

void main() {
  late FocusNode field;
  late List<String> pressed;

  setUp(() {
    field = FocusNode();
    pressed = [];
    addTearDown(field.dispose);
  });

  Widget page() => Scaffold(
        body: Column(
          children: [
            TextField(focusNode: field),
            for (var i = 0; i < 3; i++)
              TextButton(onPressed: () => pressed.add('$i'), child: Text('Button $i')),
          ],
        ),
      );

  testWidgets('Escape goes back one step, from a text field too', (tester) async {
    screen(tester);
    final runtime = uiRuntime();
    fill(runtime);
    await tester.pumpWidget(overlayApp(runtime, home: page()));
    await openViewer(tester, runtime);
    await tester.tap(find.text('Network'));
    await settle(tester);
    await tester.tap(find.textContaining('/v1/products'));
    await settle(tester);
    expect(find.text('Copy cURL'), findsOneWidget);

    await _press(tester, LogicalKeyboardKey.escape);
    expect(find.text('Copy cURL'), findsNothing);
    expect(viewer, findsOneWidget);

    await tester.tap(find.descendant(of: viewer, matching: find.byType(TextField)));
    await settle(tester);
    await _press(tester, LogicalKeyboardKey.escape);
    expect(viewer, findsNothing);

    await tester.tap(button);
    await settle(tester);
    expect(sheet, findsOneWidget);
    await _press(tester, LogicalKeyboardKey.escape);
    expect(sheet, findsNothing);

    runtime.recorder.add('console', {'logs': <Object>[]});
    await tester.tap(button);
    await settle(tester);
    await tester.tap(find.text('Upload logs'));
    await settle(tester);
    await tester.tap(find.byType(TextField).last);
    await settle(tester);
    await _press(tester, LogicalKeyboardKey.escape);
    expect(sheet, findsOneWidget);
    await finish(tester);
  });

  testWidgets('Tab and Enter stay in LOGSPY', (tester) async {
    screen(tester, const Size(1200, 800));
    final runtime = uiRuntime();
    fill(runtime);
    await tester.pumpWidget(overlayApp(runtime, home: page()));
    field.requestFocus();
    await settle(tester);
    await openViewer(tester, runtime);
    expect(field.hasFocus, isFalse);
    expect(_focusIsInLogSpy, isTrue);
    for (var i = 0; i < 40; i++) {
      await _press(tester, LogicalKeyboardKey.tab);
      expect(_focusIsInLogSpy, isTrue, reason: 'after Tab ${i + 1}');
    }
    expect(viewer, findsOneWidget);
    expect(pressed, isEmpty);
    await finish(tester);
  });

  testWidgets('the focus goes back to where it was', (tester) async {
    screen(tester);
    final runtime = uiRuntime();
    await tester.pumpWidget(overlayApp(runtime, home: page()));
    field.requestFocus();
    await settle(tester);

    if (kIsWeb) {
      // In a browser a tap beside a text field takes its focus, in any app.
      LogSpyScope.read(tester.element(button)).ui.openSheet(LogSpySheet.connection);
    } else {
      await tester.tap(button);
    }
    await settle(tester);
    expect(field.hasFocus, isFalse);
    await tester.tap(find.text('View logs'));
    await settle(tester);
    expect(_focusIsInLogSpy, isTrue);
    await tester.tap(find.descendant(of: viewer, matching: find.byType(TextField)));
    await settle(tester);
    await tester.tap(find.byTooltip('Close'));
    await settle(tester);
    expect(viewer, findsNothing);
    expect(field.hasFocus, isTrue);
    await finish(tester);
  });

  testWidgets('without anything open, keys are the app\'s', (tester) async {
    screen(tester);
    final runtime = uiRuntime();
    await tester.pumpWidget(overlayApp(runtime, home: page()));
    field.requestFocus();
    await settle(tester);
    await _press(tester, LogicalKeyboardKey.tab);
    await _press(tester, LogicalKeyboardKey.enter);
    expect(pressed, ['0']);
    expect(button, findsOneWidget);
    await finish(tester);
  });

  testWidgets('a LogSpyViewer passes Escape on when it has nothing to close', (tester) async {
    screen(tester, const Size(1200, 800));
    final runtime = uiRuntime();
    fill(runtime);
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: nav, home: page()));
    unawaited(showDialog<void>(
      context: nav.currentContext!,
      builder: (_) => const Dialog(child: LogSpyViewer()),
    ));
    await settle(tester);
    final embedded = find.byKey(const ValueKey('logspy-embedded-viewer'));
    final search = find.descendant(of: embedded, matching: find.byType(TextField));
    await tester.tap(find.text('Network'));
    await settle(tester);
    await tester.tap(find.textContaining('/v1/products'));
    await settle(tester);
    expect(find.text('Copy cURL'), findsOneWidget);
    // The focus is on one of its buttons.
    await _press(tester, LogicalKeyboardKey.tab);
    expect(_focusIsInLogSpy, isTrue);
    await _press(tester, LogicalKeyboardKey.escape);
    expect(find.text('Copy cURL'), findsNothing);
    expect(embedded, findsOneWidget);

    await tester.tap(search);
    await settle(tester);
    await _press(tester, LogicalKeyboardKey.escape);
    expect(embedded, findsNothing);
    await finish(tester);
  });

  testWidgets('and with nothing around it that could take it, nothing breaks', (tester) async {
    screen(tester);
    uiRuntime();
    await tester.pumpWidget(const Directionality(
      textDirection: TextDirection.ltr,
      child: DefaultTextEditingShortcuts(child: LogSpyViewer()),
    ));
    await settle(tester);
    await tester.tap(find.byType(TextField));
    await settle(tester);
    Actions.invoke(tester.element(find.byType(EditableText)), const DismissIntent());
    expect(tester.takeException(), isNull);
    await finish(tester);
  });
}
