import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/capture/performance.dart';

void main() {
  test('aggregates frame timings, jank count, and startup marks', () {
    var clock = DateTime(2026, 1, 1, 12, 0, 0);
    final perf = PerformanceCapture(maxSamples: 2, now: () => clock);

    clock = clock.add(const Duration(milliseconds: 350));
    expect(perf.markStartup('first_frame'), 350);

    final s1 = perf.recordSample(
      buildDurationsMs: [4, 6, 8, 20],
      rasterDurationsMs: [3, 5, 7, 10],
      jankFrames: 1,
      rssBytes: 64 * 1024 * 1024,
      route: '/home',
    );
    expect(s1.jankFrames, 1);
    expect(s1.p95BuildMs, 20);
    expect(s1.toJson()['rssMb'], 64.0);

    perf.recordSample(
      buildDurationsMs: [2],
      rasterDurationsMs: [2],
      jankFrames: 0,
    );
    perf.recordSample(
      buildDurationsMs: [3],
      rasterDurationsMs: [3],
      jankFrames: 0,
    );
    expect(perf.samples, hasLength(2));
    expect(perf.summary(), contains('Startup: first_frame=350ms'));
  });
}
