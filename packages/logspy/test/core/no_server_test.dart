// LOGSPY with no server address: the viewer works and nothing is sent.
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/logspy.dart';
import 'package:logspy/src/core/remote_settings.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/transport/socket.dart';
import 'package:logspy/src/ui/export.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ui/ui_harness.dart';

const _local = LogSpyConfig(enabled: true, server: '');

void main() {
  tearDown(LogSpyRuntime.reset);

  testWidgets('ensure starts it, records, and stays off the network', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final runtime = LogSpyRuntime.ensure(_local)!;
    addTearDown(LogSpyRuntime.reset);
    expect(LogSpy.isEnabled, isTrue);
    await tester.pumpWidget(overlayApp(runtime));
    await tester.pump(const Duration(seconds: 4));
    LogSpy.log('hello');
    await tester.pump();
    expect(runtime.store.logs.map((e) => e.text), contains('hello'));
    expect(runtime.socket.state.value, LogSpyConnection.off);
    expect(LogSpy.debugLink, isNull);
    expect(fullExport(runtime), contains('Server: none'));
    await finish(tester);
  });

  for (final server in ['', '   ', 'http://']) {
    testWidgets('no request and no socket for server "$server"', (tester) async {
      SharedPreferences.setMockInitialValues({});
      var calls = 0;
      final runtime = LogSpyRuntime.forTest(
        _local.copyWith(server: server),
        activate: true,
        install: true,
        httpClient: MockClient((_) async {
          calls++;
          return http.Response('{}', 200);
        }),
        channelFactory: (_) {
          calls++;
          throw StateError('no socket expected');
        },
      );
      // Reports switched on by a server the app used before.
      runtime.applySettings(LogSpyRemoteSettings.fromJson({
        'version': 1,
        'settings': {
          'reports': {'errors': true, 'requests': true},
        },
      })!);
      await tester.pumpWidget(overlayApp(runtime));
      await tester.pump(const Duration(seconds: 4));
      LogSpy.log('boom', level: LogSpyLevel.error);
      runtime.socket.retryNow();
      await tester.pump(const Duration(minutes: 2));
      expect(calls, 0);
      await finish(tester);
    });
  }

  test('an upload says that there is no server', () async {
    SharedPreferences.setMockInitialValues({});
    final runtime = LogSpyRuntime.forTest(_local, activate: true);
    LogSpy.log('one');
    await expectLater(
      runtime.recorder.upload(title: 't', note: 'n'),
      throwsA(isA<StateError>().having((e) => e.message, 'message', contains('no server'))),
    );
  });

  testWidgets('the sheet leaves out what needs a server', (tester) async {
    SharedPreferences.setMockInitialValues({});
    screen(tester);
    final runtime = LogSpyRuntime.forTest(_local, activate: true);
    addTearDown(LogSpyRuntime.reset);
    await tester.pumpWidget(overlayApp(runtime));
    await tester.tap(button);
    await settle(tester);
    expect(find.text('On this device only'), findsOneWidget);
    expect(find.textContaining('set LOGSPY_SERVER'), findsOneWidget);
    expect(find.text('View logs'), findsOneWidget);
    for (final gone in ['Copy debug link', 'Start recording', 'Upload logs (nothing yet)']) {
      expect(find.text(gone), findsNothing);
    }
    await tester.tap(find.text('View logs'));
    await settle(tester);
    expect(viewer, findsOneWidget);
    await finish(tester);
  });

  testWidgets('with a server the sheet is as before', (tester) async {
    screen(tester);
    final runtime = uiRuntime();
    await tester.pumpWidget(overlayApp(runtime));
    await tester.tap(button);
    await settle(tester);
    expect(find.text('On this device only'), findsNothing);
    expect(find.text('Copy debug link'), findsOneWidget);
    expect(find.text('Start recording'), findsOneWidget);
    await finish(tester);
  });
}
