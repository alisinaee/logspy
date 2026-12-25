// The page of one request: what one looks for comes first, and only once.
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/model/entries.dart';
import 'package:logspy/src/model/websocket_entry.dart';

import 'ui_harness.dart';

LogSpyNetworkEntry _request({
  String method = 'GET',
  String source = 'dio',
  int status = 200,
  List<MapEntry<String, String>> headers = const [],
}) =>
    LogSpyNetworkEntry(
      id: 'r',
      method: method,
      url: Uri.parse('https://api.test/orders'),
      startTime: DateTime(2026),
      source: source,
      requestHeaders: headers,
    )
      ..status = status
      ..statusText = status == 200 ? 'OK' : 'Failed'
      ..readyState = 4
      ..endTime = DateTime(2026, 1, 1, 0, 0, 1);

/// What the row called [name] says, or null when there is none.
String? _row(WidgetTester tester, String name) {
  final label = find.text(name);
  if (label.evaluate().isEmpty) return null;
  final row = find.ancestor(of: label, matching: find.byType(Row)).first;
  return tester
      .widget<SelectableText>(find.descendant(of: row, matching: find.byType(SelectableText)))
      .data;
}

void main() {
  Future<LogSpyRuntime> open(WidgetTester tester, LogSpyNetworkEntry entry) async {
    screen(tester, const Size(700, 3000));
    final runtime = uiRuntime();
    runtime.store.upsertRequest(entry);
    await tester.pumpWidget(overlayApp(runtime));
    await openViewer(tester, runtime);
    await tester.tap(find.text('Network'));
    await settle(tester);
    await tester.tap(find.textContaining('/orders'));
    await settle(tester);
    expect(find.text('Copy cURL'), findsOneWidget);
    return runtime;
  }

  testWidgets('the bodies come before the headers, each with a copy button', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,
        (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map<Object?, Object?>)['text']! as String);
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));

    final long = {'text': 'x' * 300000};
    await open(
      tester,
      _request(method: 'POST', headers: const [MapEntry('accept', '*/*')])
        ..requestBody = '{"id":1}'
        ..responseHeaders = const [MapEntry('server', 'test')]
        ..responseBody = jsonEncode(long),
    );
    final cards = [
      for (final title in [
        'General',
        'Response body',
        'Request body',
        'Response headers',
        'Request headers',
      ])
        tester.getTopLeft(find.text(title)).dy,
    ];
    expect(cards, [...cards]..sort());

    await tester.tap(find.byTooltip('Copy request body'));
    await settle(tester);
    expect(find.text('Body copied'), findsOneWidget);
    expect(copied, ['{\n  "id": 1\n}']);
    // All of it, also when only the first part is on the page.
    await tester.tap(find.byTooltip('Copy response body'));
    await settle(tester);
    expect(jsonDecode(copied.last), long);
    await finish(tester);
  });

  testWidgets('a long body shows its first lines until asked for all', (tester) async {
    String lines(int count) => [for (var i = 1; i <= count; i++) 'line $i of it'].join('\n');
    String shown(int i) => tester
        .widgetList<SelectableText>(find.byType(SelectableText))
        .map((w) => w.data!)
        .where((text) => text.startsWith('line 1 of it'))
        .elementAt(i);
    final runtime = await open(
      tester,
      _request(method: 'POST')
        ..responseBody = lines(500)
        ..requestBody = lines(60),
    );
    expect(shown(0), lines(40));
    // Not for a few lines more.
    expect(shown(1), lines(60));
    await tester.tap(find.text('Show all'));
    await settle(tester);
    expect(shown(0), lines(500));
    expect(find.text('Show all'), findsNothing);

    // It stays so when the page is built again.
    runtime.store.addLog(LogSpyLogEntry(
      id: 'new',
      time: DateTime(2026),
      level: LogSpyLevel.info,
      text: 'a new line',
      source: LogSpySource.api,
    ));
    await settle(tester);
    expect(shown(0), lines(500));
    await finish(tester);

    // One line without an end, as of JSON that is not valid.
    await open(tester, _request()..responseBody = 'line 1 of it${'x' * 250000}');
    expect(shown(0), hasLength(3000));
    await tester.tap(find.text('Show all'));
    await settle(tester);
    expect(shown(0), hasLength(200000));
    expect(find.textContaining('Copy the body to get all of it'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('a request that failed says so once', (tester) async {
    await open(
      tester,
      _request(status: 0)
        ..error = 'Connection refused'
        ..responseReason = 'Connection refused',
    );
    expect(_row(tester, 'Status'), 'Failed');
    expect(find.text('Connection refused'), findsOneWidget);
    // Nothing was sent and nothing came back.
    for (final title in ['Response body', 'Request body', 'Response headers', 'Request headers']) {
      expect(find.text(title), findsNothing, reason: title);
    }
    await finish(tester);
  });

  testWidgets('a request that broke off keeps the status it had', (tester) async {
    await open(
      tester,
      _request()
        ..error = 'Connection closed'
        ..responseReason = 'Connection closed',
    );
    expect(_row(tester, 'Status'), 'Failed after 200 OK');
    expect(find.text('Connection closed'), findsOneWidget);
    expect(find.text('Response body'), findsNothing);
    await finish(tester);
  });

  testWidgets('shows an empty card only where something is missing', (tester) async {
    final runtime = await open(tester, _request());
    expect(find.text('No response body.'), findsOneWidget);
    expect(find.text('No headers captured.'), findsOneWidget);
    expect(find.text('Response headers'), findsOneWidget);
    expect(find.text('Request headers'), findsNothing);
    expect(find.text('Request body'), findsNothing);
    expect(find.byTooltip('Copy response body'), findsNothing);
    await finish(tester);
    runtime.store.clear();

    await open(
      tester,
      _request(method: 'POST', status: 0)
        ..readyState = 1
        ..statusText = '',
    );
    expect(_row(tester, 'Status'), 'Pending');
    expect(find.text('Waiting for the response.'), findsOneWidget);
    expect(find.text('No request body.'), findsOneWidget);
    expect(find.text('Response headers'), findsNothing);
    await finish(tester);
  });

  testWidgets('uses words that mean something', (tester) async {
    for (final (source, client) in const [
      ('io', 'HttpClient (dart:io)'),
      ('dio', 'Dio'),
      ('http', 'package:http'),
      ('my_client', 'my_client'),
    ]) {
      await open(tester, _request(source: source));
      expect(_row(tester, 'Client'), client);
      expect(_row(tester, 'Kind'), 'API calls (JSON, text, forms)');
      await finish(tester);
    }
  });

  testWidgets('a WebSocket has messages, not a body', (tester) async {
    await open(
      tester,
      LogSpyWebSocketEntry(
        id: 'r',
        url: Uri.parse('wss://live.test/orders'),
        startTime: DateTime(2026),
      )
        ..addMessage(LogSpyWebSocketMessage(
          seq: 1,
          sent: false,
          data: 'hello there',
          time: DateTime(2026),
        ))
        ..status = 200
        ..readyState = 4,
    );
    expect(_row(tester, 'Client'), 'WebSocket');
    expect(find.text('hello there'), findsOneWidget);
    for (final title in ['Response body', 'Request body', 'Response headers', 'Request headers']) {
      expect(find.text(title), findsNothing, reason: title);
    }
    await finish(tester);
  });
}
