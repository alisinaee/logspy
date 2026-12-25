// The page of one request: what it prepares stays as it is while the app goes
// on logging.
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/model/entries.dart';

import 'ui_harness.dart';

const _pixel =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJg'
    'gg==';

LogSpyNetworkEntry _request({String? request, String? response}) => LogSpyNetworkEntry(
      id: 'r',
      method: 'POST',
      url: Uri.parse('https://api.test/one'),
      startTime: DateTime(2026),
      source: 'dio',
    )
      ..requestBody = request
      ..responseBody = response
      ..readyState = 4
      ..status = 200;

Future<void> _open(WidgetTester tester, LogSpyRuntime runtime, LogSpyNetworkEntry entry) async {
  runtime.store.upsertRequest(entry);
  await tester.pumpWidget(overlayApp(runtime));
  await openViewer(tester, runtime);
  await tester.tap(find.text('Network'));
  await settle(tester);
  await tester.tap(find.text('/one'));
  await settle(tester);
}

/// Waits long enough for the viewer to show a new line.
Future<void> _log(WidgetTester tester, LogSpyRuntime runtime) async {
  runtime.store.addLog(LogSpyLogEntry(
    id: 'new',
    time: DateTime(2026),
    level: LogSpyLevel.info,
    text: 'a new line',
    source: LogSpySource.api,
  ));
  await settle(tester);
}

void main() {
  testWidgets('a new log line does not format the bodies again', (tester) async {
    screen(tester, const Size(900, 3000));
    final runtime = uiRuntime();
    await _open(tester, runtime, _request(request: '{"a":1}', response: '{"b":[1,2]}'));

    Iterable<String> bodies() => tester
        .widgetList<SelectableText>(find.byType(SelectableText))
        .map((w) => w.data ?? '')
        .where((text) => text.startsWith('{'));
    final before = bodies().toList();
    expect(before, ['{\n  "b": [\n    1,\n    2\n  ]\n}', '{\n  "a": 1\n}']);

    await _log(tester, runtime);
    for (final (i, text) in bodies().indexed) {
      expect(identical(text, before[i]), isTrue, reason: text);
    }
    await finish(tester);
  });

  testWidgets('a new log line leaves the image alone, a new body changes it', (tester) async {
    screen(tester, const Size(900, 3000));
    final runtime = uiRuntime();
    final entry = _request(response: 'data:image/png;base64,$_pixel');
    await _open(tester, runtime, entry);

    ImageProvider image() => tester.widget<Image>(find.byType(Image)).image;
    final before = image();
    expect((before as MemoryImage).bytes, base64Decode(_pixel));

    await _log(tester, runtime);
    expect(image(), before);

    runtime.store.upsertRequest(entry..responseBody = '{"now":"text"}');
    await settle(tester);
    expect(find.byType(Image), findsNothing);
    expect(find.text('{\n  "now": "text"\n}'), findsOneWidget);
    await finish(tester);
  });
}
