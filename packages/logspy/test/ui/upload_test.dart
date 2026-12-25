// How an upload from the device ends: said once, where the tester looks.
import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logspy/src/core/runtime.dart';

import 'ui_harness.dart';

final _toast = find.byKey(const ValueKey('logspy-toast'));

void main() {
  /// Sends the logs from the sheet. The server answers with [answer].
  Future<LogSpyRuntime> upload(WidgetTester tester, Future<http.Response> answer) async {
    screen(tester);
    final runtime = uiRuntime();
    runtime.recorder
      ..add('console', {'logs': <Object>[]})
      ..add('console', {'logs': <Object>[]});
    await tester.pumpWidget(overlayApp(runtime));
    await tester.tap(button);
    await settle(tester);
    await tester.tap(find.text('Upload logs'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, 'the total is wrong');
    await http.runWithClient(
      () => tester.tap(find.text('Upload')),
      () => MockClient((_) => answer),
    );
    await settle(tester);
    expect(find.text('Uploading…'), findsOneWidget);
    return runtime;
  }

  testWidgets('the sheet says so, and nothing covers its button', (tester) async {
    final answer = Completer<http.Response>();
    await upload(tester, answer.future);
    answer.complete(http.Response('{}', 200));
    await settle(tester);
    expect(find.textContaining('Uploaded 2 items'), findsOneWidget);
    expect(_toast, findsNothing);
    await tester.tap(find.text('Done'));
    await settle(tester);
    expect(find.text('Done'), findsNothing);
    expect(sheet, findsNothing);
    await finish(tester);
  });

  testWidgets('a toast says so when the sheet is closed', (tester) async {
    for (final (response, text) in [
      (http.Response('{}', 200), 'Uploaded 2 items'),
      (http.Response('', 502), '502'),
    ]) {
      final answer = Completer<http.Response>();
      await upload(tester, answer.future);
      await tester.tap(find.byTooltip('Close'));
      await settle(tester);
      expect(_toast, findsNothing);
      answer.complete(response);
      await settle(tester);
      expect(find.descendant(of: _toast, matching: find.textContaining(text)), findsOneWidget);
      expect(tester.takeException(), isNull);
      await finish(tester);
    }
  });

  testWidgets('the Upload button stays reachable in landscape with the keyboard open',
      (tester) async {
    for (final (size, kb) in const [(Size(844, 390), 180.0), (Size(952, 426), 260.0)]) {
      screen(tester, size);
      tester.view.padding = const FakeViewPadding(top: 24);
      final runtime = uiRuntime();
      runtime.recorder.add('console', {'logs': <Object>[]});
      await tester.pumpWidget(overlayApp(runtime));
      await tester.tap(button);
      await settle(tester);
      await tester.ensureVisible(find.text('Upload logs'));
      await settle(tester);
      await tester.tap(find.text('Upload logs'));
      await settle(tester);

      // Open the soft keyboard on the Note field.
      await tester.tap(find.byType(TextField).last);
      tester.view.viewInsets = FakeViewPadding(bottom: kb);
      await settle(tester);
      await tester.enterText(find.byType(TextField).last, 'hand test');
      await settle(tester);
      expect(tester.takeException(), isNull);

      final uploadSheet = find.byKey(const ValueKey('logspy-upload'));
      final sheetRect = tester.getRect(
        find.descendant(of: uploadSheet, matching: find.byType(Material)).first,
      );
      // Stays below the status bar and above the keyboard.
      expect(sheetRect.top, greaterThanOrEqualTo(24));
      expect(sheetRect.bottom, lessThanOrEqualTo(size.height - kb));

      // Scroll up to Title and edit it while the keyboard stays open.
      await tester.drag(find.byType(SingleChildScrollView), const Offset(0, 150));
      await settle(tester);
      await tester.enterText(find.byType(TextField).first, 'Checkout bug');
      await settle(tester);

      // Scroll down to the Upload button while the keyboard is open and tap it.
      await tester.drag(find.byType(SingleChildScrollView), const Offset(0, -200));
      await settle(tester);
      final uploadRect = tester.getRect(find.text('Upload'));
      expect(uploadRect.bottom, lessThanOrEqualTo(size.height - kb));
      expect(uploadRect.top, greaterThanOrEqualTo(sheetRect.top));

      var uploaded = false;
      await http.runWithClient(
        () => tester.tap(find.text('Upload')),
        () => MockClient((_) async {
          uploaded = true;
          return http.Response('{}', 200);
        }),
      );
      await settle(tester);
      expect(uploaded, isTrue);
      expect(find.textContaining('Uploaded 1'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await finish(tester);
    }
  });
}
