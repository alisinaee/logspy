// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/capture/system.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ui_harness.dart';

void main() {
  testWidgets('Routes, Storage and System show no-match messages when searching', (tester) async {
    screen(tester, const Size(800, 800));
    final runtime = uiRuntime();
    SharedPreferences.setMockInitialValues({'user_theme': 'dark'});
    fill(runtime);
    runtime.system = const SystemSnapshot(
      os: 'Android',
      osVersion: '15',
      sections: {
        'Device': {'Model': 'Pixel'},
      },
    );
    runtime.diagnostics.info('Connected');
    await tester.pumpWidget(overlayApp(runtime));
    await openViewer(tester, runtime);

    await tester.enterText(find.byType(TextField), 'zzz');
    await settle(tester);

    await tester.tap(find.text('Routes'));
    await settle(tester);
    expect(find.text('No page changes match your search.'), findsOneWidget);
    expect(find.textContaining('No page changes yet.'), findsNothing);

    await tester.tap(find.text('Storage'));
    await settle(tester);
    expect(find.text('Nothing matches your search.'), findsOneWidget);
    expect(find.textContaining('Nothing saved yet.'), findsNothing);

    await tester.tap(find.text('System'));
    await settle(tester);
    expect(find.text('Nothing on System matches your search.'), findsOneWidget);
    expect(find.text('LOGSPY messages'), findsNothing);

    await finish(tester);
  });
}
