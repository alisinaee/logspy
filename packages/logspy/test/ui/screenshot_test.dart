// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/ui/overlay.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ui_harness.dart';

void main() {
  tearDown(() {
    LogSpyMask.capturing.value = false;
    LogSpyRuntime.reset();
  });

  testWidgets('LogSpyMask hides child only while capturing', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: LogSpyMask(child: Text('4111-1111-1111-1234')),
        ),
      ),
    );

    expect(find.text('4111-1111-1111-1234'), findsOneWidget);
    LogSpyMask.capturing.value = true;
    await tester.pump();
    final hiddenVis = tester.widget<Visibility>(find.byType(Visibility));
    expect(hiddenVis.visible, isFalse);
    LogSpyMask.capturing.value = false;
    await tester.pump();
    expect(find.byType(Visibility), findsNothing);
    expect(find.text('4111-1111-1111-1234'), findsOneWidget);
  });

  testWidgets('takeScreenshot respects allowScreenshot and pause', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final disabledRuntime = LogSpyRuntime.forTest(
      const LogSpyConfig(enabled: true, server: 'localhost:1', allowScreenshot: false),
      activate: true,
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => LogSpyOverlay(runtime: disabledRuntime, child: child!),
        home: const Scaffold(body: Center(child: Text('Secret'))),
      ),
    );
    await settle(tester);
    expect(await disabledRuntime.takeScreenshot(), isNull);

    LogSpyRuntime.reset();
    final enabledRuntime = LogSpyRuntime.forTest(
      const LogSpyConfig(enabled: true, server: 'localhost:1', allowScreenshot: true),
      activate: true,
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => LogSpyOverlay(runtime: enabledRuntime, child: child!),
        home: const Scaffold(body: Center(child: Text('Visible'))),
      ),
    );
    await settle(tester);

    enabledRuntime.paused = true;
    expect(await enabledRuntime.takeScreenshot(), isNull);
    enabledRuntime.paused = false;
    expect(enabledRuntime.screenshotCapture, isNotNull);

    await finish(tester);
  });

  test('triggerShake invokes onShake callback or opens viewer', () {
    SharedPreferences.setMockInitialValues({});
    var shook = 0;
    final r1 = LogSpyRuntime.forTest(
      LogSpyConfig(
        enabled: true,
        server: 'localhost:1',
        ui: LogSpyUi(onShake: () => shook++),
      ),
      activate: true,
    );
    r1.triggerShake();
    expect(shook, 1);

    LogSpyRuntime.reset();
    final r2 = LogSpyRuntime.forTest(
      const LogSpyConfig(
        enabled: true,
        server: 'localhost:1',
        ui: LogSpyUi(openOnShake: true),
      ),
      activate: true,
    );
    final before = r2.openViewerRequests.value;
    r2.triggerShake();
    expect(r2.openViewerRequests.value, before + 1);
  });
}
