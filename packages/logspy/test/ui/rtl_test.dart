// Right to left, narrow and wide screens, large text: nothing may overflow.
// An overflow is reported as an exception, which fails the test.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/logspy.dart';

import 'ui_harness.dart';

const _rtl = LogSpyStrings(
  textDirection: TextDirection.rtl,
  copyCurl: 'کپی دستور کامل برای تکرار این درخواست',
  copyRequest: 'کپی درخواست و پاسخ به همراه همهٔ سرآیندها و بدنه‌ها',
  saveRecording: 'ذخیرهٔ ضبط و فرستادن برای دیگران',
  actions: 'عملیاتی که برنامه برای آزمایش‌کننده دارد',
  durationSeconds: '{count} ثانیه',
  filterPending: 'در انتظار پاسخ',
);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder.first);
  await settle(tester);
  await tester.tap(finder.first);
  await settle(tester);
}

void main() {
  for (final size in const [Size(320, 640), Size(390, 844), Size(1280, 800)]) {
    for (final (scale, strings) in [(1.0, _rtl), (2.0, _rtl), (2.0, const LogSpyStrings())]) {
      final direction = strings.textDirection == null ? 'left to right' : 'right to left';
      testWidgets('${size.width.toInt()} px, text x$scale, $direction', (tester) async {
        screen(tester, size);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final runtime = uiRuntime(LogSpyUi(
          strings: strings,
          title: 'A rather long product name',
          logo: const Icon(Icons.bolt),
        ))
          ..actions.add('Add to cart', () => 'ok');
        fill(runtime);
        await tester.pumpWidget(overlayApp(runtime));
        await settle(tester);

        await _tap(tester, button);
        await _tap(tester, find.text(strings.startRecording));
        await _tap(tester, find.text(strings.settings));
        await _tap(tester, find.byTooltip(strings.close));
        await _tap(tester, button);
        await _tap(tester, find.text(strings.saveRecording));
        await _tap(tester, find.text(strings.upload));
        await _tap(tester, find.byTooltip(strings.close));
        runtime.recorder.stop();

        await openViewer(tester, runtime);
        for (final tab in [
          strings.tabNetwork,
          strings.tabRoutes,
          strings.tabErrors,
          strings.tabStorage,
          strings.tabSystem,
          strings.tabConsole,
        ]) {
          await _tap(tester, find.text(tab));
        }
        await tester.longPress(find.textContaining('line 4'));
        await settle(tester);
        await _tap(tester, find.byTooltip(strings.cancelSelection));
        await _tap(tester, find.text(strings.tabNetwork));
        await _tap(tester, find.textContaining('/v1/products'));
        expect(find.text(strings.copyCurl), findsOneWidget);
        // Code stays left to right inside a right to left page.
        final response = find.byWidgetPredicate(
          (w) => w is SelectableText && (w.data ?? '').contains('"message"'),
        );
        await tester.dragUntilVisible(response, find.byType(ListView), const Offset(0, -200));
        await settle(tester);
        final body = tester.widget<SelectableText>(response);
        expect(body.textDirection, TextDirection.ltr);
        await finish(tester);
      });
    }
  }
}
