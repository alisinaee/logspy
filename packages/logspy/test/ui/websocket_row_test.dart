// A WebSocket in the Network tab: not a request with an answer.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/model/websocket_entry.dart';

import 'ui_harness.dart';

LogSpyWebSocketEntry _socket(String name, {int status = 200, int? code, String? reason}) =>
    LogSpyWebSocketEntry(
      id: name,
      url: Uri.parse('wss://live.test/$name'),
      startTime: DateTime(2026),
    )
      ..status = status
      ..statusText = reason ?? (code == null ? 'OK' : 'Connection Closed')
      ..closeCode = code
      ..closeReason = reason
      ..readyState = status == 0 ? 0 : 4;

Color? _color(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text)).style!.color;

void main() {
  Future<LogSpyRuntime> start(WidgetTester tester) async {
    screen(tester);
    final runtime = uiRuntime();
    runtime.store
      ..upsertRequest(_socket('connecting', status: 0))
      ..upsertRequest(_socket('live'))
      ..upsertRequest(_socket('done', code: 1000))
      ..upsertRequest(_socket('kicked', code: 4000, reason: 'server said bye'));
    await tester.pumpWidget(overlayApp(runtime));
    await openViewer(tester, runtime);
    await tester.tap(find.text('Network'));
    await settle(tester);
    return runtime;
  }

  testWidgets('says that it is open, or with which code it was closed', (tester) async {
    await start(tester);
    expect(find.text('WS'), findsNWidgets(4));
    expect(find.text('GET'), findsNothing);
    expect(find.text('200'), findsNothing);
    final t = themeOf(tester, viewer);
    expect(_color(tester, 'Open'), t.success);
    expect(_color(tester, 'Closed 1000'), t.mutedForeground);
    expect(_color(tester, 'Closed 4000'), t.destructive);

    await tester.tap(find.text('/kicked'));
    await settle(tester);
    expect(find.text('WS /kicked'), findsOneWidget);
    expect(find.text('Closed 4000 server said bye'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('can be found by that', (tester) async {
    await start(tester);
    Future<void> filter(String name) async {
      await tester.tap(find.text(name).first);
      await settle(tester);
    }

    await filter('Failed');
    expect(find.text('WS'), findsOneWidget);
    expect(find.text('/kicked'), findsOneWidget);
    await filter('Pending');
    expect(find.text('WS'), findsOneWidget);
    expect(find.text('/connecting'), findsOneWidget);
    await filter('All');
    for (final (text, name) in const [
      ('4000', '/kicked'),
      ('said bye', '/kicked'),
      ('open', '/live')
    ]) {
      await tester.enterText(find.byType(TextField), text);
      await settle(tester);
      expect(find.text('WS'), findsOneWidget, reason: text);
      expect(find.text(name), findsOneWidget, reason: text);
    }
    await finish(tester);
  });
}
