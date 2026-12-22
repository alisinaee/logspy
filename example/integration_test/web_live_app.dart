// The app that tool/web_live.dart runs in a real browser. `integration_test`
// has no browser driver here, so this page does everything by itself and the
// checker reads the result from the panel side.
import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy_example/client.dart';
import 'package:logspy_talker/logspy_talker.dart';

final _navigator = GlobalKey<NavigatorState>();

void main() => LogSpy.run(() async {
  LogSpyTalker.attach(talker);
  runApp(
    MaterialApp(
      navigatorKey: _navigator,
      navigatorObservers: [LogSpy.navigatorObserver],
      builder: LogSpy.overlay,
      home: const Scaffold(body: Center(child: Text('LOGSPY web live test'))),
    ),
  );
  await WidgetsBinding.instance.endOfFrame;

  // ignore: avoid_print
  print('web print line');
  debugPrint('web debugPrint line');
  LogSpy.log('web runtime', data: {'wasm': kIsWasm});
  talker.info('web Talker line');
  await dio.get<Object?>('/todos/1');
  await dio.get<Object?>('/does-not-exist').then((_) {}, onError: (Object _) {});
  await client.post(
    Uri.parse('https://jsonplaceholder.typicode.com/posts'),
    headers: {'Authorization': 'Bearer web-live-secret'},
    body: '{"title":"web"}',
  );
  FlutterError.reportError(FlutterErrorDetails(exception: StateError('web Flutter error')));
  unawaited(Future<void>.error(StateError('web async error')));
  unawaited(
    _navigator.currentState!.push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/web-details'),
        builder: (_) => const Scaffold(body: Text('Details')),
      ),
    ),
  );
  LogSpy.log('web live done');
}, onError: (error, stack) {});
