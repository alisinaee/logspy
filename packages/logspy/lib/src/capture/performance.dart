import 'dart:collection';

import 'package:flutter/scheduler.dart';

import '../core/config.dart';
import '../model/entries.dart';
import '../platform/memory.dart';

/// One 1-second performance bucket combining frame timings and memory RSS.
class PerformanceSample {
  /// Creates a sample.
  const PerformanceSample({
    required this.time,
    required this.fps,
    required this.p95BuildMs,
    required this.p95RasterMs,
    required this.jankFrames,
    required this.frameCount,
    this.rssBytes,
    this.route = '',
  });

  /// Bucket timestamp.
  final DateTime time;

  /// Observed frames per second.
  final double fps;

  /// 95th-percentile build duration in milliseconds.
  final double p95BuildMs;

  /// 95th-percentile raster duration in milliseconds.
  final double p95RasterMs;

  /// Number of frames whose total time exceeded 16.67 ms (missed 60 FPS).
  final int jankFrames;

  /// Total frames recorded in this sample.
  final int frameCount;

  /// Process RSS in bytes on native platforms (null on web).
  final int? rssBytes;

  /// Active route when the sample finished.
  final String route;

  /// Wire-friendly JSON map.
  Map<String, Object?> toJson() => {
        'time': time.millisecondsSinceEpoch,
        'fps': double.parse(fps.toStringAsFixed(1)),
        'p95BuildMs': double.parse(p95BuildMs.toStringAsFixed(2)),
        'p95RasterMs': double.parse(p95RasterMs.toStringAsFixed(2)),
        'jankFrames': jankFrames,
        'frameCount': frameCount,
        if (rssBytes != null) 'rssMb': double.parse((rssBytes! / (1024 * 1024)).toStringAsFixed(1)),
        if (route.isNotEmpty) 'route': route,
      };
}

/// Opt-in frame timing, jank, startup-mark, and memory RSS recorder.
class PerformanceCapture {
  /// Creates a capture instance.
  PerformanceCapture({
    this.maxSamples = 60,
    DateTime Function()? now,
  })  : _now = now ?? DateTime.now,
        _startedAt = (now ?? DateTime.now)();

  /// Maximum rolling samples retained in memory.
  final int maxSamples;
  final DateTime Function() _now;
  final DateTime _startedAt;

  final ListQueue<PerformanceSample> _samples = ListQueue();
  final Map<String, int> _startupMarks = {};
  bool _attached = false;

  /// Rolling samples, oldest first.
  List<PerformanceSample> get samples => List.unmodifiable(_samples);

  /// Startup milestones in milliseconds since creation.
  Map<String, int> get startupMarks => Map.unmodifiable(_startupMarks);

  /// Latest sample, or null before any frames arrive.
  PerformanceSample? get latest => _samples.isEmpty ? null : _samples.last;

  /// Attaches to [SchedulerBinding.instance.addTimingsCallback]. Safe to call
  /// multiple times.
  void start() {
    if (_attached) return;
    try {
      SchedulerBinding.instance.addTimingsCallback(_onTimings);
      _attached = true;
    } catch (_) {
      // No binding yet (e.g. unit test without WidgetsBinding).
    }
  }

  /// Removes the timings callback.
  void dispose() {
    if (!_attached) return;
    _attached = false;
    try {
      SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    } catch (_) {}
  }

  /// Records a named startup milestone in milliseconds since start.
  int markStartup(String name) {
    final ms = _now().difference(_startedAt).inMilliseconds;
    _startupMarks[name] = ms;
    return ms;
  }

  void _onTimings(List<FrameTiming> timings) {
    if (timings.isEmpty) return;
    final builds = <double>[];
    final rasters = <double>[];
    var jank = 0;
    for (final t in timings) {
      final b = t.buildDuration.inMicroseconds / 1000.0;
      final r = t.rasterDuration.inMicroseconds / 1000.0;
      builds.add(b);
      rasters.add(r);
      if (t.totalSpan.inMicroseconds > 16667) jank++;
    }
    recordSample(
      buildDurationsMs: builds,
      rasterDurationsMs: rasters,
      jankFrames: jank,
      rssBytes: currentRssBytes(),
    );
  }

  /// Records a sample directly (used by `_onTimings` and unit tests).
  PerformanceSample recordSample({
    required List<double> buildDurationsMs,
    required List<double> rasterDurationsMs,
    required int jankFrames,
    int? rssBytes,
    String route = '',
  }) {
    final count = buildDurationsMs.length;
    final fps = count.toDouble().clamp(0.0, 120.0);
    final sample = PerformanceSample(
      time: _now(),
      fps: fps,
      p95BuildMs: _p95(buildDurationsMs),
      p95RasterMs: _p95(rasterDurationsMs),
      jankFrames: jankFrames,
      frameCount: count,
      rssBytes: rssBytes,
      route: route,
    );
    _samples.add(sample);
    while (_samples.length > maxSamples) {
      _samples.removeFirst();
    }
    return sample;
  }

  /// Human-readable summary for the `/perf` command and System tab.
  String summary() {
    final lines = <String>[];
    final last = latest;
    if (last == null) {
      lines.add('No frame timings recorded yet.');
    } else {
      final rss = last.rssBytes == null
          ? 'n/a'
          : '${(last.rssBytes! / (1024 * 1024)).toStringAsFixed(1)} MB';
      lines.add(
        'Latest: ${last.fps.toStringAsFixed(1)} fps | p95 build ${last.p95BuildMs.toStringAsFixed(1)} ms | '
        'p95 raster ${last.p95RasterMs.toStringAsFixed(1)} ms | jank ${last.jankFrames}/${last.frameCount} | RSS $rss',
      );
    }
    if (_startupMarks.isNotEmpty) {
      final marks = _startupMarks.entries.map((e) => '${e.key}=${e.value}ms').join(', ');
      lines.add('Startup: $marks');
    }
    return lines.join('\n');
  }

  /// Emits a structured log line for the latest sample.
  void emitLatest(
    void Function({
      required LogSpyLevel level,
      required List<Object?> parts,
      required LogSpySource source,
      String? tag,
    }) emit,
  ) {
    final last = latest;
    if (last == null) return;
    emit(
      level: last.jankFrames > 0 ? LogSpyLevel.warn : LogSpyLevel.info,
      tag: 'perf',
      source: LogSpySource.api,
      parts: ['perf', last.toJson()],
    );
  }

  static double _p95(List<double> values) {
    if (values.isEmpty) return 0;
    final sorted = List<double>.from(values)..sort();
    final idx = ((sorted.length - 1) * 0.95).round();
    return sorted[idx];
  }
}
