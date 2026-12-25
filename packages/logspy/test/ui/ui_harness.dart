// A running overlay with something to show, for the customization tests.
// ignore_for_file: public_member_api_docs
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/model/entries.dart';
import 'package:logspy/src/ui/customization.dart';
import 'package:logspy/src/ui/overlay.dart';
import 'package:logspy/src/ui/theme.dart';
import 'package:logspy/src/ui/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

final button = find.byKey(const ValueKey('logspy-button'));
final viewer = find.byKey(const ValueKey('logspy-viewer'));
final sheet = find.byKey(const ValueKey('logspy-connection'));

LogSpyRuntime uiRuntime([LogSpyUi? ui, LogSpyTheme? theme]) {
  SharedPreferences.setMockInitialValues({});
  final runtime = LogSpyRuntime.forTest(
    LogSpyConfig(enabled: true, server: 'localhost:1', ui: ui, theme: theme),
    activate: true,
  );
  addTearDown(LogSpyRuntime.reset);
  return runtime;
}

void screen(WidgetTester tester, [Size size = const Size(400, 800)]) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Widget overlayApp(LogSpyRuntime runtime, {Widget? home, ThemeData? theme}) => MaterialApp(
      theme: theme,
      builder: (context, child) => LogSpyOverlay(runtime: runtime, child: child!),
      home: home ?? const Scaffold(body: Center(child: Text('The app'))),
    );

Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  // An animation that begins after a frame counts from the next one.
  await tester.pump(const Duration(milliseconds: 16));
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  // A LogSpyViewer starts the runtime: let that finish, then stop the socket.
  await tester.pump(const Duration(seconds: 4));
  LogSpyRuntime.reset();
  // LOGSPY's late check waits for a frame, then for five seconds. In a browser
  // a connection that gets no answer is given up after ten.
  tester.binding.scheduleFrame();
  await tester.pump();
  await tester.pump(const Duration(seconds: 11));
}

Future<void> openViewer(WidgetTester tester, LogSpyRuntime runtime) async {
  runtime.openViewerRequests.value++;
  await settle(tester);
}

/// The colours LOGSPY is drawing with right now.
LogSpyTheme themeOf(WidgetTester tester, Finder below) =>
    LogSpyScope.read(tester.element(below)).theme;

void fill(LogSpyRuntime runtime) {
  final store = runtime.store;
  for (final (i, level) in LogSpyLevel.values.indexed) {
    store.addLog(LogSpyLogEntry(
      id: 'l$i',
      time: DateTime(2026, 1, 2, 3, 4, 5),
      level: level,
      text: 'line $i with a fairly long message that has to wrap on a narrow phone screen',
      tag: 'checkout',
      stackTrace: '#0 main (package:app/main.dart:1)',
      source: LogSpySource.api,
    ));
  }
  store.upsertRequest(LogSpyNetworkEntry(
    id: 'r1',
    method: 'OPTIONS',
    url: Uri.parse('https://a-very-long-host-name.example.com/v1/products/123456?page=2&q=coffee'),
    startTime: DateTime(2026, 1, 2, 3, 4, 5),
    source: 'dio',
    requestHeaders: [const MapEntry('content-type', 'application/json')],
  )
    ..status = 404
    ..statusText = 'Not Found'
    ..readyState = 4
    ..endTime = DateTime(2026, 1, 2, 3, 4, 17)
    ..responseBody = '{"message":"no"}');
  store.addRoute(LogSpyRouteEntry(
    time: DateTime(2026, 1, 2),
    operation: 'push',
    kind: 'page',
    name: '/a/rather/long/route/name/for/a/phone',
    address: '/a/rather/long/route/name/for/a/phone?from=home',
  ));
}
