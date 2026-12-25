import 'package:flutter_test/flutter_test.dart';

import 'ui_harness.dart';

void main() {
  testWidgets('Clear all logs shows Undo and restores entries', (tester) async {
    screen(tester);
    final runtime = uiRuntime();
    fill(runtime);
    await tester.pumpWidget(overlayApp(runtime));
    await openViewer(tester, runtime);

    expect(runtime.store.logs, isNotEmpty);
    await tester.tap(find.byTooltip('Clear all logs'));
    await settle(tester);

    expect(runtime.store.logs, isEmpty);
    expect(runtime.store.requests, isEmpty);
    expect(runtime.store.routes, isEmpty);
    expect(find.text('All logs cleared'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await settle(tester);

    expect(runtime.store.logs, hasLength(5));
    expect(runtime.store.requests, hasLength(1));
    expect(runtime.store.routes, hasLength(1));
    expect(find.text('All logs cleared'), findsNothing);

    await finish(tester);
  });
}
