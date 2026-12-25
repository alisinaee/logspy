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

class ExampleApp extends StatefulWidget {
  const ExampleApp({super.key});

  @override
  State<ExampleApp> createState() => _ExampleAppState();
}

class _ExampleAppState extends State<ExampleApp> {
  int _count = 0;

  @override
  void initState() {
    super.initState();
    LogSpy.identify('user_42', traits: {'plan': 'pro'});
    LogSpy.addAction('Reset counter', () {
      setState(() => _count = 0);
      return 'Counter reset';
    });
  }

  void _increment() {
    setState(() => _count++);
    LogSpy.log(
      'Button tapped',
      level: LogSpyLevel.info,
      data: {'count': _count, 'source': 'example'},
      tag: 'example',
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'LOGSPY example',
      builder: LogSpy.overlay,
      navigatorObservers: [LogSpy.navigatorObserver],
      home: Scaffold(
        appBar: AppBar(title: const Text('LOGSPY example')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Count: $_count'),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _increment,
                child: const Text('Send a log'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: LogSpy.openViewer,
                child: const Text('Open viewer'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
