// An empty Network tab must not look like a fault of LOGSPY.
import 'package:flutter/foundation.dart' show kIsWeb;
// ignore: deprecated_member_use
import 'package:flutter/material.dart' show TextField;
import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/model/entries.dart';
import 'package:logspy/src/ui/network_tab.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ui_harness.dart';

void main() {
  Future<void> open(WidgetTester tester, {required bool ioHttpClient}) async {
    screen(tester, const Size(900, 800));
    SharedPreferences.setMockInitialValues({});
    final runtime = LogSpyRuntime.forTest(
      LogSpyConfig(
        enabled: true,
        server: 'localhost:1',
        capture: LogSpyCapture(ioHttpClient: ioHttpClient),
      ),
      activate: true,
    );
    addTearDown(LogSpyRuntime.reset);
    await tester.pumpWidget(overlayApp(runtime));
    await openViewer(tester, runtime);
    await tester.tap(find.text('Network'));
    await settle(tester);
    expect(find.textContaining('No requests yet.'), findsOneWidget);
  }

  testWidgets('says which requests it can see when that is not all of them', (tester) async {
    await open(tester, ioHttpClient: false);
    expect(
      find.textContaining('made with logspy_dio, LogSpyHttpClient or LogSpyWebSocketChannel'),
      findsOneWidget,
    );
    await finish(tester);
  });

  // A browser has no dart:io to look into, whatever the setting says.
  testWidgets('says so in a browser, and only there', (tester) async {
    await open(tester, ioHttpClient: true);
    expect(find.textContaining('LogSpyHttpClient'), kIsWeb ? findsOneWidget : findsNothing);
    await finish(tester);
  });

  LogSpyNetworkEntry makeEntry(
    String id,
    String method,
    String url, {
    String? requestBody,
  }) =>
      LogSpyNetworkEntry(
        id: id,
        method: method,
        url: Uri.parse(url),
        startTime: DateTime(2026, 1, 2, 3, 4, 5),
        source: 'dio',
        requestBody: requestBody,
      )
        ..status = 200
        ..statusText = 'OK'
        ..readyState = 4
        ..endTime = DateTime(2026, 1, 2, 3, 4, 6);

  testWidgets('shows GraphQL operationName in list, detail header, and search', (tester) async {
    screen(tester, const Size(900, 800));
    final runtime = uiRuntime();
    runtime.store.upsertRequest(makeEntry(
      'g1',
      'POST',
      'https://api.example.com/graphql',
      requestBody: '{"operationName":"GetCart","query":"query GetCart { cart { id } }"}',
    ));
    runtime.store.upsertRequest(makeEntry(
      'g2',
      'POST',
      'https://api.example.com/graphql',
      requestBody: '{"operationName":"Checkout","query":"mutation Checkout { pay }"}',
    ));
    runtime.store.upsertRequest(makeEntry(
      'r1',
      'POST',
      'https://api.example.com/api/orders',
      requestBody: '{"item":1}',
    ));
    runtime.store.upsertRequest(makeEntry(
      'r2',
      'GET',
      'https://api.example.com/v1/users',
    ));

    await tester.pumpWidget(overlayApp(runtime));
    await openViewer(tester, runtime);
    await tester.tap(find.text('Network'));
    await settle(tester);

    expect(find.text('/graphql · GetCart'), findsOneWidget);
    expect(find.text('/graphql · Checkout'), findsOneWidget);
    expect(find.text('/api/orders'), findsOneWidget);
    expect(find.text('/v1/users'), findsOneWidget);

    await tester.tap(find.text('/graphql · GetCart'));
    await settle(tester);
    expect(find.text('POST /graphql · GetCart'), findsOneWidget);

    await tester.tap(find.byTooltip('Back to requests'));
    await settle(tester);

    await tester.enterText(find.byType(TextField), 'getcart');
    await settle(tester);
    expect(find.text('/graphql · GetCart'), findsOneWidget);
    expect(find.text('/graphql · Checkout'), findsNothing);
    expect(find.text('/api/orders'), findsNothing);
    expect(find.text('/v1/users'), findsNothing);

    await finish(tester);
  });

  test('ignores malformed, non-string, empty, array, and oversized bodies', () {
    final cases = <String?>[
      null,
      '',
      'plain text',
      '{"operationName": "GetCart"',
      '{"operationName": 123}',
      '{"operationName": null}',
      '{"operationName": "   "}',
      '[{"operationName": "GetCart"}]',
      '{"operationName":"Huge","query":"${'a' * 100000}"}',
    ];
    for (var i = 0; i < cases.length; i++) {
      final entry = makeEntry(
        'bad$i',
        'POST',
        'https://api.example.com/graphql',
        requestBody: cases[i],
      );
      expect(graphqlOperationName(entry), isNull, reason: 'case $i');
      expect(requestLabel(entry), '/graphql', reason: 'case $i');
    }
  });
}
