// What the app logs or throws while its widgets build, with the LOGSPY sheet
// open on top of it.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/capture/errors.dart';
import 'package:logspy/src/core/logspy.dart';

import 'ui_harness.dart';

class _Page extends StatefulWidget {
  const _Page(this.body, {super.key});
  final Widget Function(int turn) body;
  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  int _turn = 0;
  void next() => setState(() => _turn++);
  @override
  Widget build(BuildContext context) => widget.body(_turn);
}

/// Rebuilds [body] once under the open sheet. Returns how many items LOGSPY
/// recorded and the errors Flutter reported.
Future<(int, List<String>)> _rebuild(WidgetTester tester, Widget Function(int turn) body) async {
  screen(tester);
  final runtime = uiRuntime();
  final page = GlobalKey<_PageState>();
  await tester.pumpWidget(overlayApp(runtime, home: Scaffold(body: _Page(body, key: page))));
  await settle(tester);
  await tester.tap(button);
  await settle(tester);
  expect(sheet, findsOneWidget);

  var recorded = 0;
  // A loop would never give control back to the test: end it from inside.
  runtime.recorder.onItem = (_, __, ___) {
    if (++recorded > 20) runtime.paused = true;
  };
  final errors = <String>[];
  final before = FlutterError.onError;
  FlutterError.onError = (details) => errors.add(details.exceptionAsString());
  final hooks = ErrorHooks.install(runtime);
  try {
    page.currentState!.next();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
  } finally {
    hooks.uninstall();
    FlutterError.onError = before;
  }
  runtime.recorder.onItem = null;
  await finish(tester);
  return (recorded, errors);
}

void main() {
  testWidgets('a line logged during a build is recorded once', (tester) async {
    final (recorded, errors) = await _rebuild(tester, (turn) {
      if (turn > 0) LogSpy.log('building');
      return Text('$turn');
    });
    expect(errors, isEmpty);
    expect(recorded, 1);
  });

  testWidgets('an exception thrown during a build is recorded once', (tester) async {
    final (recorded, errors) = await _rebuild(
      tester,
      (turn) => Builder(
        key: ValueKey(turn),
        builder: (_) => turn > 0 ? throw StateError('bad build') : const Text('0'),
      ),
    );
    expect(errors, [contains('bad build')]);
    expect(recorded, 1);
  });

  testWidgets('an overflow brings no second error with it', (tester) async {
    final (recorded, errors) = await _rebuild(
      tester,
      (turn) => SizedBox(
        width: 50,
        child: Row(
          key: ValueKey(turn),
          children: [SizedBox(width: turn > 0 ? 400 : 10, height: 10)],
        ),
      ),
    );
    expect(errors, [contains('overflowed')]);
    expect(recorded, 1);
  });
}
