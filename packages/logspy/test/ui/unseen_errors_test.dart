import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/model/entries.dart';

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
}
