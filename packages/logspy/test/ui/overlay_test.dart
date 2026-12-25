import 'package:flutter/foundation.dart' show kIsWeb;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/model/entries.dart';
import 'package:logspy/src/ui/overlay.dart';
import 'package:shared_preferences/shared_preferences.dart';

LogSpyRuntime _runtime() =>
    LogSpyRuntime.forTest(const LogSpyConfig(enabled: true, server: 'localhost:1'));

Future<void> _phone(WidgetTester tester) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Widget _app(LogSpyRuntime runtime, {VoidCallback? onTap}) => MaterialApp(
      builder: (context, child) => LogSpyOverlay(runtime: runtime, child: child!),
      home: Scaffold(
        body: Center(
          child: GestureDetector(
            key: const Key('app-target'),
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: const SizedBox(width: 200, height: 200, child: Text('The app')),
          ),
        ),
      ),
    );

Future<void> _finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

LogSpyLogEntry _log(String id, String text, {LogSpyLevel level = LogSpyLevel.log}) =>
    LogSpyLogEntry(
      id: id,
      time: DateTime(2026, 1, 2, 3, 4, 5, 6),
      level: level,
      text: text,
      source: LogSpySource.api,
    );

Future<void> _openViewer(WidgetTester tester, LogSpyRuntime runtime) async {
  runtime.openViewerRequests.value++;
  await tester.pump(const Duration(milliseconds: 200));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('renders the app and the button', (tester) async {
    await _phone(tester);
    final runtime = _runtime();
    await tester.pumpWidget(_app(runtime));
    await tester.pump();
    expect(find.text('The app'), findsOneWidget);
    expect(find.byKey(const ValueKey('logspy-button')), findsOneWidget);
    expect(find.text('LS'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('hides the button when the config says so', (tester) async {
    await _phone(tester);
    final runtime = LogSpyRuntime.forTest(
      const LogSpyConfig(enabled: true, server: 'localhost:1', showFloatingButton: false),
    );
    await tester.pumpWidget(_app(runtime));
    await tester.pump();
    expect(find.byKey(const ValueKey('logspy-button')), findsNothing);
    await _finish(tester);
  });

  testWidgets('badge counts errors', (tester) async {
    await _phone(tester);
    final runtime = _runtime();
    await tester.pumpWidget(_app(runtime));
    runtime.store.addLog(_log('e1', 'boom', level: LogSpyLevel.error));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('1'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('tapping the button opens the connection sheet', (tester) async {
    await _phone(tester);
    final runtime = _runtime();
    await tester.pumpWidget(_app(runtime));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('logspy-button')));
    await tester.pump();
    expect(find.text('Copy debug link'), findsOneWidget);
    expect(find.text('Keep logs on this device'), findsOneWidget);
    expect(find.text('View logs'), findsOneWidget);
    expect(find.text('Upload logs (nothing yet)'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('viewer shows console and network entries', (tester) async {
    await _phone(tester);
    final runtime = _runtime();
    await tester.pumpWidget(_app(runtime));
    runtime.store.addLog(_log('a', 'first line'));
    runtime.store.addLog(_log('b', 'second line', level: LogSpyLevel.warn));
    final request = LogSpyNetworkEntry(
      id: 'r1',
      method: 'GET',
      url: Uri.parse('https://api.example.com/v1/users?page=2'),
      startTime: DateTime(2026, 1, 2, 3, 4, 5),
      source: 'io',
    )
      ..status = 200
      ..statusText = 'OK'
      ..readyState = 4
      ..endTime = DateTime(2026, 1, 2, 3, 4, 6)
      ..contentType = 'application/json'
      ..responseBody = '{"a":1}';
    runtime.store.upsertRequest(request);
    await _openViewer(tester, runtime);

    expect(find.text('LOGSPY'), findsOneWidget);
    expect(find.text('first line'), findsOneWidget);
    expect(find.text('second line'), findsOneWidget);

    await tester.tap(find.text('Network'));
    await tester.pump();
    expect(find.text('/v1/users?page=2'), findsOneWidget);
    expect(find.text('api.example.com'), findsOneWidget);
    expect(find.text('200'), findsOneWidget);

    await tester.tap(find.text('/v1/users?page=2'));
    await tester.pump();
    expect(find.text('Copy cURL'), findsOneWidget);
    expect(find.text('Response body'), findsOneWidget);
    expect(find.textContaining('"a": 1'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('empty states use plain words', (tester) async {
    await _phone(tester);
    final runtime = _runtime();
    await tester.pumpWidget(_app(runtime));
    await _openViewer(tester, runtime);
    await tester.tap(find.text('Network'));
    await tester.pump();
    expect(
      kIsWeb
          ? find.textContaining('No requests yet. Here LOGSPY can only see requests made with')
          : find.text('No requests yet. Requests appear here as the app makes them.'),
      findsOneWidget,
    );
    await _finish(tester);
  });

  testWidgets('upload sheet refuses a blank note', (tester) async {
    await _phone(tester);
    final runtime = _runtime()..recorder.add('console', {'x': 1});
    await tester.pumpWidget(_app(runtime));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('logspy-button')));
    await tester.pump();
    await tester.tap(find.text('Upload logs'));
    await tester.pump();
    expect(find.text('Upload'), findsOneWidget);
    await tester.tap(find.text('Upload'));
    await tester.pump();
    expect(find.text('Add a note so others know what to look for.'), findsOneWidget);
    expect(runtime.recorder.hasUploadable, isTrue);
    await _finish(tester);
  });

  testWidgets('touches outside the button reach the app while closed', (tester) async {
    await _phone(tester);
    final runtime = _runtime();
    var taps = 0;
    await tester.pumpWidget(_app(runtime, onTap: () => taps++));
    await tester.pump();
    await tester.tap(find.byKey(const Key('app-target')));
    await tester.pump();
    expect(taps, 1);
    // Opening the sheet covers the app.
    await tester.tap(find.byKey(const ValueKey('logspy-button')));
    await tester.pump();
    expect(taps, 1);
    await tester.tapAt(const Offset(200, 100));
    await tester.pump();
    expect(find.text('Copy debug link'), findsNothing);
    expect(taps, 1);
    await _finish(tester);
  });

  testWidgets('the button snaps to an edge after a drag', (tester) async {
    await _phone(tester);
    final runtime = _runtime();
    await tester.pumpWidget(_app(runtime));
    await tester.pump();
    final finder = find.byKey(const ValueKey('logspy-button'));
    await tester.drag(finder, const Offset(-250, -100));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(finder).dx, 8);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('logspy.button.v1'), contains('"left":true'));
    await _finish(tester);
  });

  testWidgets('works inside a plain WidgetsApp', (tester) async {
    await _phone(tester);
    final runtime = _runtime();
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xFF000000),
        builder: (context, child) => LogSpyOverlay(runtime: runtime, child: child!),
        pageRouteBuilder: <T>(settings, builder) =>
            PageRouteBuilder<T>(settings: settings, pageBuilder: (c, a, s) => builder(c)),
        home: const Center(child: Text('plain app')),
      ),
    );
    await tester.pump();
    expect(find.text('plain app'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('logspy-button')));
    await tester.pump();
    expect(find.text('Copy debug link'), findsOneWidget);
    await tester.tap(find.text('View logs'));
    await tester.pump();
    runtime.store.addLog(_log('z', 'hello from widgets app'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('hello from widgets app'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'nothing like this');
    await tester.pump();
    expect(find.textContaining('Nothing matches'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('wide screens get a centred panel', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final runtime = _runtime();
    await tester.pumpWidget(_app(runtime));
    await _openViewer(tester, runtime);
    final width = tester.getSize(find.byKey(const ValueKey('logspy-viewer'))).width;
    expect(width, 1200);
    expect(tester.getSize(find.text('LOGSPY')).width, lessThan(200));
    final search = tester.getRect(find.byType(TextField));
    expect(search.right - search.left, lessThan(720));
    await _finish(tester);
  });

  testWidgets('narrow phone toolbar separates filter chips from action buttons', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final runtime = _runtime();
    await tester.pumpWidget(_app(runtime));
    await _openViewer(tester, runtime);

    final chipWidgets = [find.text('All'), find.text('info'), find.text('error')];
    final actionButtons = [
      find.byTooltip('Copy all'),
      find.byTooltip('Download this tab'),
      find.byTooltip('Download all'),
      find.byTooltip('Clear all logs'),
    ];
    for (final chip in chipWidgets) {
      final chipRect = tester.getRect(chip);
      for (final btn in actionButtons) {
        final btnRect = tester.getRect(btn);
        expect(chipRect.overlaps(btnRect), isFalse, reason: '$chip must not overlap $btn');
      }
    }
    await _finish(tester);
  });
}
