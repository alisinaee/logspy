// ignore: deprecated_member_use
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'ui_harness.dart';

void main() {
  for (final platform in [TargetPlatform.macOS, TargetPlatform.android]) {
    testWidgets('search field is centred with the close button on $platform', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      screen(tester, const Size(900, 700));
      final runtime = uiRuntime();
      await tester.pumpWidget(overlayApp(runtime));
      await settle(tester);
      await openViewer(tester, runtime);

      final searchIcon = find.descendant(of: viewer, matching: find.byIcon(Icons.search));
      final closeIcon = find.descendant(of: viewer, matching: find.byIcon(Icons.close));
      expect(searchIcon, findsOneWidget);
      expect(closeIcon, findsOneWidget);
      final difference = (tester.getCenter(searchIcon).dy - tester.getCenter(closeIcon).dy).abs();
      debugDefaultTargetPlatformOverride = null;
      expect(difference, lessThanOrEqualTo(0.5), reason: 'search and close centres differ');

      await finish(tester);
    });
  }
}
