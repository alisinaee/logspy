// What a screen reader is told.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ui_harness.dart';

List<SemanticsNode> _nodes(WidgetTester tester) {
  final found = <SemanticsNode>[];
  void visit(SemanticsNode node) {
    if (!node.isInvisible) found.add(node);
    // One item, whatever it is made of.
    if (node.mergeAllDescendantsIntoThisNode) return;
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  // The view has the root of the whole tree.
  visit(tester.getSemantics(find.byType(MaterialApp)).owner!.rootSemanticsNode!);
  return found;
}

bool _says(WidgetTester tester, String text) => _nodes(tester).any((n) => n.label.contains(text));

void main() {
  testWidgets('the app is not read while LOGSPY covers it', (tester) async {
    final handle = tester.ensureSemantics();
    screen(tester);
    final runtime = uiRuntime();
    await tester.pumpWidget(overlayApp(runtime));
    await settle(tester);
    expect(_says(tester, 'The app'), isTrue);

    await tester.tap(button);
    await settle(tester);
    expect(_says(tester, 'View logs'), isTrue);
    expect(_says(tester, 'The app'), isFalse);

    await tester.tap(find.text('View logs'));
    await settle(tester);
    expect(_says(tester, 'Console'), isTrue);
    expect(_says(tester, 'The app'), isFalse);

    await tester.tap(find.byTooltip('Close'));
    await settle(tester);
    expect(_says(tester, 'The app'), isTrue);
    await finish(tester);
    handle.dispose();
  });

  for (final size in const [Size(400, 800), Size(1200, 800)]) {
    testWidgets('everything that can be tapped has a name, ${size.width} wide', (tester) async {
      final handle = tester.ensureSemantics();
      screen(tester, size);
      final runtime = uiRuntime();
      fill(runtime);
      await tester.pumpWidget(overlayApp(runtime));

      void check(String where) {
        for (final node in _nodes(tester)) {
          final data = node.getSemanticsData();
          if (!data.hasAction(SemanticsAction.tap)) continue;
          expect(
            '${data.label}${data.tooltip}${data.hint}${data.value}',
            isNotEmpty,
            reason: '$where: a button of ${node.rect.size}',
          );
        }
      }

      await tester.tap(button);
      await settle(tester);
      check('sheet');
      await tester.tap(find.text('Settings'));
      await settle(tester);
      check('settings');
      await openViewer(tester, runtime);
      check('console');
      await tester.tap(find.text('Network'));
      await settle(tester);
      check('network');
      await tester.tap(find.textContaining('/v1/products'));
      await settle(tester);
      check('request');
      await finish(tester);
      handle.dispose();
    });
  }

  testWidgets('a filter can be set by a screen reader and from the keyboard', (tester) async {
    final handle = tester.ensureSemantics();
    screen(tester);
    final runtime = uiRuntime();
    fill(runtime);
    await tester.pumpWidget(overlayApp(runtime));
    await openViewer(tester, runtime);
    final lines = find.textContaining('with a fairly long message');
    expect(lines, findsNWidgets(5));

    final info = _nodes(tester).singleWhere((node) => node.label == 'Info');
    expect(info.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    info.owner!.performAction(info.id, SemanticsAction.tap);
    await settle(tester);
    expect(lines, findsOneWidget);

    // Tab goes from the chip that has the focus to the next one.
    Focus.of(tester.element(find.text('Info'))).requestFocus();
    await settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(lines, findsNWidgets(5));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(find.textContaining('line 3'), findsOneWidget);
    expect(lines, findsOneWidget);
    await finish(tester);
    handle.dispose();
  });

  testWidgets('the floating button has its own semantics bounds and does not swallow the app',
      (tester) async {
    final handle = tester.ensureSemantics();
    screen(tester);
    final runtime = uiRuntime();
    await tester.pumpWidget(overlayApp(runtime));
    await settle(tester);
    final node = _nodes(tester).singleWhere((n) => n.label.startsWith('LOGSPY'));
    expect(node.rect.width, lessThan(100));
    expect(node.rect.height, lessThan(100));
    expect(node.rect.width, greaterThanOrEqualTo(44));
    expect(node.rect.height, greaterThanOrEqualTo(44));
    await finish(tester);
    handle.dispose();
  });
}
