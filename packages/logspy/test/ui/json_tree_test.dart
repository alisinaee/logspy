// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/ui/json_tree.dart';
import 'package:logspy/src/ui/customization.dart';
import 'package:logspy/src/ui/theme.dart';
import 'package:logspy/src/ui/widgets.dart';

import 'ui_harness.dart';

void main() {
  test('countBodyMatches counts case-insensitive occurrences', () {
    expect(countBodyMatches('Foo foo FOO bar', 'foo'), 3);
    expect(countBodyMatches('abc', ''), 0);
    expect(countBodyMatches('', 'x'), 0);
  });

  testWidgets('JsonTreeView expands and collapses nested nodes', (tester) async {
    final runtime = uiRuntime();
    final theme = LogSpyTheme.dark();
    final ui = LogSpyController(runtime);
    addTearDown(ui.dispose);
    const data = {
      'user': {'name': 'Ali', 'active': true},
      'items': [1, 2],
    };

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LogSpyScope(
            runtime: runtime,
            theme: theme,
            ui: ui,
            look: const LogSpyUi(),
            child: const SingleChildScrollView(
              child: JsonTreeView(data: data, initialExpandDepth: 1),
            ),
          ),
        ),
      ),
    );

    expect(find.text('{2}'), findsWidgets);
    expect(find.textContaining('Ali'), findsNothing);

    await tester.tap(find.text('user: '));
    await tester.pump();

    expect(find.textContaining('"Ali"'), findsOneWidget);
    expect(find.textContaining('true'), findsOneWidget);

    await tester.tap(find.text('user: '));
    await tester.pump();

    expect(find.textContaining('"Ali"'), findsNothing);
    await finish(tester);
  });
}
