// An empty Network tab must not look like a fault of LOGSPY.
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ui_harness.dart';

void main() {
  Future<void> open(WidgetTester tester, {required bool ioHttpClient}) async {
    screen(tester, const Size(900, 800));
    SharedPreferences.setMockInitialValues({});
    final runtime = LogSpyRuntime.forTest(
      LogSpyConfig(
        enabled: true,
        server: 'localhost:1',
        capture: LogSpyCapture(ioHttpClient: ioHttpClient),
      ),
      activate: true,
    );
    addTearDown(LogSpyRuntime.reset);
    await tester.pumpWidget(overlayApp(runtime));
    await openViewer(tester, runtime);
    await tester.tap(find.text('Network'));
    await settle(tester);
    expect(find.textContaining('No requests yet.'), findsOneWidget);
  }

  testWidgets('says which requests it can see when that is not all of them', (tester) async {
    await open(tester, ioHttpClient: false);
    expect(
      find.textContaining('made with logspy_dio, LogSpyHttpClient or LogSpyWebSocketChannel'),
      findsOneWidget,
    );
    await finish(tester);
  });

  // A browser has no dart:io to look into, whatever the setting says.
  testWidgets('says so in a browser, and only there', (tester) async {
    await open(tester, ioHttpClient: true);
    expect(find.textContaining('LogSpyHttpClient'), kIsWeb ? findsOneWidget : findsNothing);
    await finish(tester);
  });
}
