import 'package:flutter/foundation.dart' show kIsWeb;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/ui/export.dart';
import 'package:logspy/src/ui/widgets.dart';

import 'ui_harness.dart';

void main() {
  test('exportFileName includes part when given', () {
    final runtime = uiRuntime();
    final at = DateTime(2026, 1, 2, 3, 4, 5);
    expect(exportFileName(runtime, at), 'logspy-20260102-030405.txt');
    expect(exportFileName(runtime, at, 'txt', 'console'), 'logspy-console-20260102-030405.txt');
    expect(exportFileName(runtime, at, 'txt', 'all'), 'logspy-all-20260102-030405.txt');
    expect(exportFileName(runtime, at, 'har', 'network'), 'logspy-network-20260102-030405.har');
  });

  testWidgets('narrow viewer toolbar omits Actions label and capitalizes level chips',
      (tester) async {
    screen(tester, const Size(390, 844));
    final runtime = uiRuntime();
    await tester.pumpWidget(overlayApp(runtime));
    await openViewer(tester, runtime);

    expect(find.text('Actions'), findsNothing);
    for (final label in ['All', 'Debug', 'Log', 'Info', 'Warning', 'Error']) {
      expect(find.text(label), findsOneWidget);
    }

    await finish(tester);
  });

  testWidgets('LsToast sits at the top on Android, and at the bottom on the web', (tester) async {
    screen(tester, const Size(400, 800));
    final runtime = uiRuntime();
    await tester.pumpWidget(overlayApp(runtime));
    runtime.openViewerRequests.value++;
    await settle(tester);
    LogSpyScope.read(tester.element(viewer)).ui.toast('Copied console');
    await settle(tester);

    final align = tester.widget<Align>(
      find.ancestor(of: find.text('Copied console'), matching: find.byType(Align)).first,
    );
    expect(align.alignment, kIsWeb ? Alignment.bottomCenter : Alignment.topCenter);

    await finish(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
