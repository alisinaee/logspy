// A minimal LOGSPY app.
//
// Run it with:
//   flutter run --dart-define=LOGSPY_ENABLED=true --dart-define=LOGSPY_SERVER=192.168.1.20:6752
//
// The full example app is at https://github.com/alisinaee/logspy/tree/main/example
// ignore_for_file: public_member_api_docs
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:logspy/logspy.dart';

void main() => LogSpy.run(() => runApp(const ExampleApp()));

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'LOGSPY example',
      builder: LogSpy.overlay,
      navigatorObservers: [LogSpy.navigatorObserver],
      home: Scaffold(
        appBar: AppBar(title: const Text('LOGSPY example')),
        body: Center(
          child: ElevatedButton(
            onPressed: () => LogSpy.log(
              'Button tapped',
              data: {'count': 1, 'source': 'example'},
              tag: 'example',
            ),
            child: const Text('Send a log'),
          ),
        ),
      ),
    );
  }
}
