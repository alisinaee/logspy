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
}
