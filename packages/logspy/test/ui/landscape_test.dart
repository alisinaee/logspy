// A phone on its side: wide like a tablet, but with little height, and with a
// camera cutout at one end.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/ui/console_tab.dart';

import 'ui_harness.dart';

final _panel = find.descendant(of: viewer, matching: find.byType(Material)).first;

void main() {
  void cutout(WidgetTester tester, {double left = 0, double right = 0}) {
    tester.view.padding = FakeViewPadding(left: left, right: right, top: 24);
  }

  testWidgets('the viewer fills a low screen', (tester) async {
    screen(tester, const Size(960, 432));
    cutout(tester, left: 52);
    final runtime = uiRuntime();
    fill(runtime);
    await tester.pumpWidget(overlayApp(runtime));
    await openViewer(tester, runtime);
    expect(tester.getRect(_panel), const Rect.fromLTWH(0, 0, 960, 432));
    expect(tester.getRect(find.byType(ConsoleTile).first).left, 52);
    expect(find.byType(ConsoleTile), findsAtLeastNWidgets(4));

    // Upright again, and on a tablet.
    screen(tester, const Size(432, 960));
    cutout(tester);
    await settle(tester);
    expect(tester.getRect(_panel), const Rect.fromLTWH(0, 0, 432, 960));
    screen(tester, const Size(1100, 800));
    await settle(tester);
    expect(tester.getSize(_panel).width, 720);
    await finish(tester);
  });

  testWidgets('the sheet keeps clear of the cutout only where it reaches it', (tester) async {
    screen(tester, const Size(960, 432));
    cutout(tester, left: 52);
    final runtime = uiRuntime();
    await tester.pumpWidget(overlayApp(runtime));
    await settle(tester);
    await tester.tap(button);
    await settle(tester);
    double left(String text) => tester.getTopLeft(find.text(text).first).dx;
    // In the middle, far from it.
    expect(left('LOGSPY'), 200 + 16);
    expect(left('Track this device'), 200 + 16);

    screen(tester, const Size(600, 432));
    await settle(tester);
    expect(left('LOGSPY'), 52 + 16);
    expect(left('Track this device'), 52 + 16);
    await finish(tester);
  });
}
