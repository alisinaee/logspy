// LOGSPY example: every capture path, next to Sentry, Talker and Dio.
//
// Run with a LOGSPY server on your network:
//   flutter run --dart-define=LOGSPY_ENABLED=true --dart-define=LOGSPY_SERVER=192.168.1.20:6752
//
// Without the flags LOGSPY stays off and the app runs as normal.
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:logspy/logspy.dart';
import 'package:logspy_dio/logspy_dio.dart';
import 'package:logspy_talker/logspy_talker.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:talker/talker.dart';
import 'package:talker_dio_logger/talker_dio_logger.dart';

final talker = Talker();

final dio = Dio(BaseOptions(baseUrl: 'https://jsonplaceholder.typicode.com'))
  ..interceptors.addAll([
    TalkerDioLogger(talker: talker),
    // Add LOGSPY last so it sees what the other interceptors did.
    LogSpyDioInterceptor(),
  ]);

final client = LogSpyHttpClient(http.Client());

/// The web demo opens the app as `?device=iphone`, `android` or `pwa`; each
/// shows up in the panel under its own title. Elsewhere the dart-defines rule.
LogSpyConfig? demoConfig() {
  if (!kIsWeb) return null;
  final title = switch (Uri.base.queryParameters['device']) {
    'iphone' => 'iPhone demo',
    'android' => 'Android demo',
    'pwa' => 'PWA demo',
    _ => null,
  };
  return title == null ? null : LogSpyConfig.fromEnvironment().copyWith(title: title);
}

// LogSpy.run goes outermost. Sentry, Crashlytics and your own zone go inside.
void main() => LogSpy.run(
  () async {
    LogSpyTalker.attach(talker);
    await SentryFlutter.init(
      (options) => options.dsn = const String.fromEnvironment('SENTRY_DSN'),
      appRunner: () => runApp(const ExampleApp()),
    );
  },
  config: demoConfig(),
  // Flutter web has no PlatformDispatcher.onError: hand uncaught async errors
  // to Sentry here. Native platforms need nothing.
  onError: kIsWeb ? (error, stack) => Sentry.captureException(error, stackTrace: stack) : null,
);

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'LOGSPY example',
      theme: ThemeData(colorSchemeSeed: const Color(0xFF8B5CF6), useMaterial3: true),
      // Adds the floating button and on-device viewer.
      builder: LogSpy.overlay,
      navigatorObservers: [LogSpy.navigatorObserver, SentryNavigatorObserver()],
      routes: {'/': (_) => const HomePage(), '/details': (_) => const DetailsPage()},
    );
  }
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final actions = <(String, IconData, FutureOr<void> Function())>[
      (
        'print and debugPrint',
        Icons.terminal,
        () {
          // ignore: avoid_print
          print('Plain print line');
          debugPrint('debugPrint line');
        },
      ),
      (
        'LogSpy.log with data',
        Icons.data_object,
        () {
          LogSpy.log(
            'Cart updated',
            level: LogSpyLevel.info,
            data: {
              'items': [
                {'sku': 'A-1', 'qty': 2},
                {'sku': 'B-7', 'qty': 1},
              ],
              'total': 129000,
            },
          );
        },
      ),
      (
        'Talker logs',
        Icons.chat_bubble_outline,
        () {
          talker.info('Talker info');
          talker.warning('Talker warning');
          talker.handle(StateError('Handled by Talker'), StackTrace.current);
        },
      ),
      (
        'Dio GET and 404',
        Icons.cloud_download_outlined,
        () async {
          await dio.get<Object?>('/todos/1');
          try {
            await dio.get<Object?>('/does-not-exist');
          } on DioException catch (error) {
            talker.warning('Dio said ${error.response?.statusCode}');
          }
        },
      ),
      (
        'http POST',
        Icons.cloud_upload_outlined,
        () async {
          await client.post(
            Uri.parse('https://jsonplaceholder.typicode.com/posts'),
            headers: {'content-type': 'application/json', 'authorization': 'Bearer secret'},
            body: '{"title":"hello","body":"from LOGSPY","userId":1}',
          );
        },
      ),
      (
        'Flutter error',
        Icons.error_outline,
        () {
          FlutterError.reportError(
            FlutterErrorDetails(
              exception: Exception('A widget failed (example)'),
              stack: StackTrace.current,
              library: 'example',
            ),
          );
        },
      ),
      (
        'Uncaught async error',
        Icons.bug_report_outlined,
        () {
          Future<void>.delayed(Duration.zero, () => throw StateError('Uncaught (example)'));
        },
      ),
      ('Open page', Icons.open_in_new, () => Navigator.of(context).pushNamed('/details')),
      (
        'Open dialog',
        Icons.chat_outlined,
        () => showDialog<void>(
          context: context,
          builder:
              (_) => const AlertDialog(
                title: Text('A dialog'),
                content: Text('Logged as a dialog route.'),
              ),
        ),
      ),
      (
        'Open sheet',
        Icons.vertical_align_bottom,
        () => showModalBottomSheet<void>(
          context: context,
          builder: (_) => const SizedBox(height: 200, child: Center(child: Text('A bottom sheet'))),
        ),
      ),
      ('Open LOGSPY viewer', Icons.visibility_outlined, LogSpy.openViewer),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('LOGSPY example')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ValueListenableBuilder(
            valueListenable: LogSpy.connection,
            builder:
                (context, state, _) => Card(
                  child: ListTile(
                    leading: const Icon(Icons.wifi_tethering),
                    title: Text(LogSpy.isEnabled ? 'LOGSPY: ${state.name}' : 'LOGSPY is off'),
                    subtitle: Text(
                      LogSpy.debugLink ?? 'Run with LOGSPY_ENABLED=true and LOGSPY_SERVER',
                    ),
                  ),
                ),
          ),
          const SizedBox(height: 8),
          for (final (label, icon, run) in actions)
            ListTile(leading: Icon(icon), title: Text(label), onTap: run),
          const SizedBox(height: 8),
          // Image requests show up in the Network tab too.
          Image.network(
            'https://picsum.photos/seed/logspy/400/160',
            height: 160,
            fit: BoxFit.cover,
          ),
        ],
      ),
    );
  }
}

class DetailsPage extends StatelessWidget {
  const DetailsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Details')),
      body: const Center(child: Text('The Routes tab shows how you got here.')),
    );
  }
}
