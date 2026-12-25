// An emoji is two UTF-16 units. Flutter throws when it has to draw one of them
// alone, and the text around it is then missing.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/capture/routes.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/logspy.dart';
import 'package:logspy/src/model/websocket_entry.dart';
import 'package:logspy/src/ui/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ui_harness.dart';

final String _half = '😀'.substring(0, 1);

void main() {
  testWidgets('a text the app has cut in an emoji shows on every tab', (tester) async {
    screen(tester, const Size(900, 800));
    final runtime = uiRuntime();
    SharedPreferences.setMockInitialValues({'draft$_half': 'value$_half'});
    await tester.pumpWidget(overlayApp(runtime));
    await settle(tester);

    LogSpy.log('line$_half');
    LogSpy.log('error$_half', level: LogSpyLevel.error);
    LogSpyNavigatorObserver().didPush(
      MaterialPageRoute<void>(
        settings: RouteSettings(name: '/page$_half'),
        builder: (_) => const SizedBox(),
      ),
      null,
    );
    runtime.network.start(
      method: 'POST',
      url: Uri.parse('https://api.test/orders'),
      source: 'dio',
      headers: [const MapEntry('content-type', 'text/plain')],
      body: 'sent$_half',
    )!
      ..headers(status: 200, headers: const [])
      ..complete(body: 'got$_half');

    await openViewer(tester, runtime);
    expect(find.text('line�'), findsOneWidget);
    for (final (tab, text) in [
      ('Routes', '/page�'),
      ('Errors', 'error�'),
      ('Storage', 'value�'),
      ('Network', '/orders'),
    ]) {
      await tester.tap(find.text(tab).first);
      await settle(tester);
      expect(find.textContaining(text), findsWidgets, reason: tab);
      expect(tester.takeException(), isNull, reason: tab);
    }
    await tester.tap(find.textContaining('/orders'));
    await settle(tester);
    expect(find.text('sent�'), findsOneWidget);
    expect(find.text('got�'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await finish(tester);
  });

  testWidgets('LOGSPY does not cut in an emoji itself', (tester) async {
    screen(tester);
    final runtime = uiRuntime();
    await tester.pumpWidget(overlayApp(runtime));
    await settle(tester);
    runtime.store.upsertRequest(
      LogSpyWebSocketEntry(
        id: 'w',
        url: Uri.parse('wss://api.test/chat'),
        startTime: DateTime(2026),
      )..addMessage(LogSpyWebSocketMessage(
          seq: 1,
          sent: false,
          data: '${'m' * 499}😀 rest',
          time: DateTime(2026),
        )),
    );
    runtime.network.start(
      method: 'GET',
      url: Uri.parse('https://api.test/long'),
      source: 'dio',
    )!
      ..headers(status: 200, headers: const [])
      ..complete(body: '${'b' * 199999}😀 rest');

    await openViewer(tester, runtime);
    await tester.tap(find.text('Network'));
    await settle(tester);
    for (final path in ['/chat', '/long']) {
      await tester.tap(find.textContaining(path));
      await settle(tester);
      expect(tester.takeException(), isNull, reason: path);
      await tester.tap(find.byIcon(Icons.arrow_back));
      await settle(tester);
    }
    await finish(tester);
  });

  test('a long error is cut before the emoji', () {
    expect(plainError('${'e' * 199}😀'), '${'e' * 199}…');
  });
}
