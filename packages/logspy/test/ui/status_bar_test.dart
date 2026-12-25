// The icons of the status bar suit LOGSPY while it is there, and the app after
// that.
// A browser has no status bar.
@TestOn('vm')
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/ui/overlay.dart';

import 'ui_harness.dart';

SystemUiOverlayStyle _icons(Brightness icons) => SystemUiOverlayStyle(
      statusBarIconBrightness: icons,
      statusBarBrightness: icons == Brightness.dark ? Brightness.light : Brightness.dark,
    );

Brightness? get _android => SystemChrome.latestStyle?.statusBarIconBrightness;
Brightness? get _ios => SystemChrome.latestStyle?.statusBarBrightness;

Future<void> _close(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Close'));
  await settle(tester);
}

void main() {
  // What other tests left behind.
  Future<void> begin(WidgetTester tester, SystemUiOverlayStyle style) async {
    SystemChrome.setSystemUIOverlayStyle(style);
    await tester.pump();
  }

  testWidgets('light on the dark viewer and sheet, then as the page has them', (tester) async {
    screen(tester);
    await begin(tester, _icons(Brightness.dark));
    final runtime = uiRuntime();
    await tester.pumpWidget(overlayApp(
      runtime,
      home: Scaffold(appBar: AppBar(systemOverlayStyle: _icons(Brightness.dark))),
    ));
    await settle(tester);
    expect(_android, Brightness.dark);

    await tester.tap(button);
    await settle(tester);
    expect(_android, Brightness.light);
    expect(_ios, Brightness.dark);
    await tester.tap(find.text('View logs'));
    await settle(tester);
    expect(_android, Brightness.light);
    await _close(tester);
    expect(_android, Brightness.dark);
    expect(_ios, Brightness.light);
    await finish(tester);
  });

  testWidgets('as the app has set them, when no page says anything', (tester) async {
    screen(tester);
    final runtime = uiRuntime();
    // A MaterialApp of a newer Flutter does.
    await tester.pumpWidget(WidgetsApp(
      color: Colors.blue,
      builder: (context, child) => LogSpyOverlay(runtime: runtime, child: child!),
      pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
          settings: settings, pageBuilder: (context, _, __) => builder(context)),
      home: const SizedBox.expand(),
    ));
    await begin(tester, _icons(Brightness.dark));
    await openViewer(tester, runtime);
    expect(_android, Brightness.light);
    await _close(tester);
    expect(_android, Brightness.dark);
    expect(_ios, Brightness.light);
    await finish(tester);
  });

  testWidgets('dark on a light viewer', (tester) async {
    screen(tester);
    final runtime = uiRuntime(null, LogSpyTheme.light());
    await tester.pumpWidget(overlayApp(runtime, theme: ThemeData.dark()));
    await begin(tester, _icons(Brightness.light));
    await openViewer(tester, runtime);
    expect(_android, Brightness.dark);
    expect(_ios, Brightness.light);
    await _close(tester);
    expect(_android, Brightness.light);
    await finish(tester);
  });

  testWidgets('another page opened meanwhile has the last word', (tester) async {
    screen(tester);
    await begin(tester, _icons(Brightness.dark));
    final runtime = uiRuntime();
    final icons = ValueNotifier(Brightness.dark);
    addTearDown(icons.dispose);
    await tester.pumpWidget(overlayApp(
      runtime,
      home: ValueListenableBuilder(
        valueListenable: icons,
        builder: (_, value, __) => Scaffold(appBar: AppBar(systemOverlayStyle: _icons(value))),
      ),
    ));
    await openViewer(tester, runtime);
    icons.value = Brightness.light;
    await settle(tester);
    await _close(tester);
    expect(_android, Brightness.light);
    await finish(tester);
  });

  testWidgets('a computer has no status bar', (tester) async {
    screen(tester);
    await begin(tester, _icons(Brightness.dark));
    final runtime = uiRuntime();
    await tester.pumpWidget(overlayApp(runtime));
    await openViewer(tester, runtime);
    expect(_android, Brightness.dark);
    await finish(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
