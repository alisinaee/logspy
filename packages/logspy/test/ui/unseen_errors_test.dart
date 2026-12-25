// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/model/entries.dart';
import 'package:logspy/src/ui/customization.dart';
import 'package:logspy/src/ui/embedded_viewer.dart';

import 'ui_harness.dart';

LogSpyLogEntry _error(String id) => LogSpyLogEntry(
      id: id,
      time: DateTime(2026, 1, 2, 3, 4, 5),
      level: LogSpyLevel.error,
      text: 'boom $id',
      source: LogSpySource.api,
    );

void main() {
  testWidgets('badge counts unseen errors and sheet opens Errors directly', (tester) async {
    screen(tester);
    final runtime = uiRuntime();
    await tester.pumpWidget(overlayApp(runtime));

    runtime.store.addLog(_error('1'));
    await settle(tester);
    expect(find.descendant(of: button, matching: find.text('1')), findsOneWidget);

    await tester.tap(button);
    await settle(tester);
    expect(find.text('View 1 new error'), findsOneWidget);

    await tester.tap(find.text('View 1 new error'));
    await settle(tester);
    expect(find.text('boom 1'), findsOneWidget);
    expect(runtime.store.unseenErrorCount, 0);

    await tester.tap(find.byTooltip('Close'));
    await settle(tester);
    expect(find.descendant(of: button, matching: find.text('1')), findsNothing);

    await tester.tap(button);
    await settle(tester);
    expect(find.text('View 1 error'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await settle(tester);

    runtime.store.addLog(_error('2'));
    await settle(tester);
    expect(find.descendant(of: button, matching: find.text('1')), findsOneWidget);

    await tester.tap(button);
    await settle(tester);
    expect(find.text('View 1 new error'), findsOneWidget);

    await finish(tester);
  });

  testWidgets('a hidden viewer does not see the errors', (tester) async {
    screen(tester);
    final runtime = uiRuntime();
    final tab = ValueNotifier(0);
    addTearDown(tab.dispose);
    await tester.pumpWidget(overlayApp(
      runtime,
      home: Scaffold(
        body: ValueListenableBuilder<int>(
          valueListenable: tab,
          builder: (_, index, __) => IndexedStack(
            index: index,
            children: const [LogSpyViewer(), Text('Another tab')],
          ),
        ),
      ),
    ));
    await settle(tester);
    await tester.ensureVisible(find.text('Errors'));
    await settle(tester);
    await tester.tap(find.text('Errors'));
    await settle(tester);

    tab.value = 1;
    await settle(tester);
    runtime.store.addLog(_error('1'));
    await settle(tester);
    expect(runtime.store.unseenErrorCount, 1);
    expect(find.descendant(of: button, matching: find.text('1')), findsOneWidget);

    tab.value = 0;
    await settle(tester);
    expect(runtime.store.unseenErrorCount, 0);
    expect(find.descendant(of: button, matching: find.text('1')), findsNothing);

    await finish(tester);
  });

  testWidgets('a custom button gets all errors and the new ones', (tester) async {
    screen(tester);
    final runtime = uiRuntime(LogSpyUi(
      button: LogSpyButton(
        builder: (context, state) => Text('${state.errorCount}/${state.newErrorCount}'),
      ),
    ));
    await tester.pumpWidget(overlayApp(runtime));
    runtime.store.addLog(_error('1'));
    await settle(tester);
    runtime.store.markErrorsSeen();
    runtime.store.addLog(_error('2'));
    await settle(tester);
    expect(find.text('2/1'), findsOneWidget);
    // Read by screen readers, as on the built-in button.
    expect(find.bySemanticsLabel(RegExp('LOGSPY, .*, 1 errors')), findsOneWidget);
    runtime.store.markErrorsSeen();
    await settle(tester);
    expect(find.text('2/0'), findsOneWidget);
    await finish(tester);
  });
}
