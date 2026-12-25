/// `capture.debugPrint` off: the text is not recorded at all, not even as the
/// `print` line that `debugPrint` writes, and still reaches the console.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../transport/fake_channel.dart';

// The one of support/fake_server.dart needs dart:io.
Future<void> until(bool Function() test) async {
  for (var i = 0; i < 500; i++) {
    if (test()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  throw StateError('Timed out');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DebugPrintCallback original;
  late FakeChannel channel;
  final console = <String>[];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    original = debugPrint;
    console.clear();
  });
  tearDown(() {
    LogSpyRuntime.reset();
    debugPrint = original;
  });

  // Runs [body] as an app under LOGSPY, with what reaches the real console in
  // [console].
  Future<void> app(
    Future<void> Function(LogSpyRuntime runtime) body, {
    LogSpyCapture capture = const LogSpyCapture(),
    Map<String, Object?> server = const {},
    DebugPrintCallback print = debugPrintSynchronously,
  }) =>
      runZoned(
        () async {
          debugPrint = print;
          var connected = false;
          final runtime = LogSpyRuntime.forTest(
            LogSpyConfig(enabled: true, server: 'srv:1', ssl: false, capture: capture),
            activate: true,
            install: true,
            httpClient: MockClient((request) async => http.Response(
                  jsonEncode(
                    request.url.path.endsWith('/settings')
                        ? {
                            'success': true,
                            'data': {
                              'version': 1,
                              'settings': {'capture': server},
                            },
                          }
                        : {
                            'data': {'address': 'room-1', 'name': 'n'},
                          },
                  ),
                  200,
                )),
            channelFactory: (_) {
              connected = true;
              return channel = FakeChannel();
            },
          );
          await until(() => connected && runtime.socket.state.value == LogSpyConnection.online);
          await runZoned(() => body(runtime), zoneSpecification: LogSpy.zoneSpecification);
        },
        zoneSpecification: ZoneSpecification(print: (_, __, ___, line) => console.add(line)),
      );

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

  // What the panel got as console lines.
  List<String> sent() => [
        for (final frame in channel.sentOf('broadcast'))
          if ((frame['content']! as Map<String, Object?>)['data'] case final Map<String, Object?> m
              when m['type'] == 'console')
            ((m['data']! as Map<String, Object?>)['logs']! as List<Object?>)
                .map((a) => (a! as Map<String, Object?>)['value'])
                .join(' '),
      ];

  for (final (name, capture, server) in [
    ('by the app', const LogSpyCapture(debugPrint: false), const <String, Object?>{}),
    ('by the server', const LogSpyCapture(), const <String, Object?>{'debugPrint': false}),
  ]) {
    test(
        'off $name',
        () => app(capture: capture, server: server, (_) async {
              debugPrint('secret line');
              debugPrint('one two three four five six', wrapWidth: 8);
              debugPrint(null);
              print('a print line'); // ignore: avoid_print
              // The same text, printed by the app itself, is a print line.
              print('secret line'); // ignore: avoid_print
              await settle();
              expect(sent(), ['a print line', 'secret line']);
              expect(console.join('\n'), contains('one two\nthree'));
              expect(console, containsAll(['secret line', 'null', 'a print line']));
              expect(console.where((l) => l == 'secret line'), hasLength(2));
            }));
  }

  test(
      'switched off and on while running',
      () => app((runtime) async {
            debugPrint('before');
            await settle();
            runtime.applySettings(LogSpyRemoteSettings.fromJson({
              'version': 2,
              'settings': {
                'capture': {'debugPrint': false},
              },
            })!);
            debugPrint('while off');
            await settle();
            runtime.applySettings(LogSpyRemoteSettings.fromJson({'version': 3, 'settings': {}})!);
            debugPrint('after');
            await settle();
            expect(sent(), ['before', 'after']);
            expect(console, containsAll(['before', 'while off', 'after']));
          }));

  test('off, with the throttled debugPrint that prints from a timer', () {
    return app(print: debugPrintThrottled, capture: const LogSpyCapture(debugPrint: false),
        (_) async {
      final long = List.filled(200, 'x' * 100);
      for (final (i, line) in long.indexed) {
        debugPrint('$i $line');
      }
      await until(() => console.length >= long.length);
      await settle();
      expect(sent(), isEmpty);
    });
  });

  test(
      'off, with a debugPrint of the app that changes the text',
      () => app(
            capture: const LogSpyCapture(debugPrint: false),
            print: (message, {wrapWidth}) =>
                debugPrintSynchronously('[app] $message', wrapWidth: wrapWidth),
            (_) async {
              debugPrint('hidden');
              await settle();
              expect(sent(), isEmpty);
              expect(console, ['[app] hidden']);
            },
          ));

  test(
      'on, with print off, the lines are recorded',
      () => app(
            capture: const LogSpyCapture(print: false),
            (_) async {
              debugPrint('kept');
              print('dropped'); // ignore: avoid_print
              await settle();
              expect(sent(), ['kept']);
            },
          ));
}
