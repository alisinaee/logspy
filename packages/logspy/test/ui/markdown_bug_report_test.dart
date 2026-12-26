import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/ui/export.dart';

import 'ui_harness.dart';

void main() {
  test('markdownBugReport includes errors, failed requests, routes, console and storage', () {
    final runtime = uiRuntime();
    fill(runtime);

    final report = markdownBugReport(
      runtime,
      storage: const [MapEntry('theme', 'dark')],
    );

    expect(report, contains('# Bug Report'));
    expect(report, contains('## Recent Errors (1)'));
    expect(report, contains('## Failed Requests (1)'));
    expect(report, contains('404'));
    expect(report, contains('## Navigation Trail (1)'));
    expect(report, contains('/a/rather/long/route/name/for/a/phone'));
    expect(report, contains('## Recent Console (5)'));
    expect(report, contains('## Storage (1)'));
    expect(report, contains('`theme`: `dark`'));
  });
}
