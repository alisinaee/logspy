import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/ui/issue_report_sheet.dart';
import 'package:logspy/src/ui/overlay.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ui_harness.dart';

Future<String> _tinyPngDataUrl() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 24, 24));
  canvas.drawRect(const Rect.fromLTWH(0, 0, 24, 24), Paint()..color = const Color(0xFF1F2937));
  final picture = recorder.endRecording();
  final image = await picture.toImage(24, 24);
  picture.dispose();
  final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  image.dispose();
  return 'data:image/png;base64,${base64Encode(bytes)}';
}

void main() {
  tearDown(LogSpyRuntime.reset);

  testWidgets('composeAnnotatedPng produces valid PNG with annotations', (tester) async {
    final dataUrl = await tester.runAsync(_tinyPngDataUrl);
    final baseBytes = base64Decode(dataUrl!.split(',').last);
    final out = await tester.runAsync(() => composeAnnotatedPng(
          Uint8List.fromList(baseBytes),
          [
            ScreenshotAnnotation.rect(ScreenshotTool.box, const Rect.fromLTRB(0.1, 0.1, 0.8, 0.8)),
            ScreenshotAnnotation.rect(ScreenshotTool.mask, const Rect.fromLTRB(0.2, 0.2, 0.5, 0.5)),
            ScreenshotAnnotation.pen(const [Offset(0.1, 0.9), Offset(0.9, 0.9)]),
          ],
        ));
    expect(out, isNotNull);
    expect(out!.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);
  });

  testWidgets('IssueReportSheet validates title, annotates, and uploads issue', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final dataUrl = await tester.runAsync(_tinyPngDataUrl);
    Map<String, Object?>? uploaded;
    final runtime = LogSpyRuntime.forTest(
      const LogSpyConfig(
        enabled: true,
        server: 'localhost:9999',
        project: 'shop',
        allowReports: true,
        allowScreenshot: true,
      ),
      activate: true,
      httpClient: MockClient((request) async {
        uploaded = jsonDecode(request.body) as Map<String, Object?>;
        return http.Response(
            '{"success":true,"data":{"accepted":1,"issueIds":["9988776655"]}}', 200);
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => LogSpyOverlay(runtime: runtime, child: child!),
        home: const Scaffold(body: Center(child: Text('Checkout Screen'))),
      ),
    );
    await settle(tester);
    runtime.screenshotCapture = () async => dataUrl;

    // Open via LogSpy.openIssueReporter()
    LogSpy.openIssueReporter();
    await settle(tester);
    await settle(tester);
    expect(find.byKey(const ValueKey('logspy-report-issue')), findsOneWidget);

    // Submitting without title shows validation error.
    await tester.ensureVisible(find.byKey(const ValueKey('logspy-issue-submit')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('logspy-issue-submit')));
    await settle(tester);
    expect(uploaded, isNull);
    expect(find.text('Enter a short title first.'), findsOneWidget);

    // Enter title, select High severity, switch tools and submit.
    await tester.ensureVisible(find.byKey(const ValueKey('logspy-issue-title')));
    await settle(tester);
    await tester.enterText(
        find.byKey(const ValueKey('logspy-issue-title')), 'Pay button misaligned');
    await tester.ensureVisible(find.byKey(const ValueKey('logspy-severity-high')));
    await tester.tap(find.byKey(const ValueKey('logspy-severity-high')));
    await tester.ensureVisible(find.byKey(const ValueKey('logspy-annotate-mask')));
    await tester.tap(find.byKey(const ValueKey('logspy-annotate-mask')));
    await tester.tap(find.byKey(const ValueKey('logspy-annotate-pen')));
    await settle(tester);

    await tester.ensureVisible(find.byKey(const ValueKey('logspy-issue-submit')));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('logspy-issue-submit')));
    await settle(tester);

    expect(uploaded, isNotNull);
    final ev = (uploaded!['events'] as List).first as Map<String, Object?>;
    expect(ev['source'], 'manual');
    expect(ev['type'], 'ManualReport:HIGH');
    expect(ev['message'], 'Pay button misaligned');
    expect('${ev['screenshot']}', startsWith('data:image/png;base64,'));

    // Sheet closes on success.
    expect(find.byKey(const ValueKey('logspy-report-issue')), findsNothing);
    await finish(tester);
  });

  test('triggerShake opens issue reporter when reportIssueOnShake is true', () {
    SharedPreferences.setMockInitialValues({});
    final runtime = LogSpyRuntime.forTest(
      const LogSpyConfig(
        enabled: true,
        server: 'localhost:1',
        ui: LogSpyUi(reportIssueOnShake: true),
      ),
      activate: true,
    );
    final before = runtime.openIssueReporterRequests.value;
    runtime.triggerShake();
    expect(runtime.openIssueReporterRequests.value, before + 1);
  });
}
