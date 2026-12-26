import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/model/entries.dart';
import 'package:logspy_logger/logspy_logger.dart';

class _RecordingOutput extends LogOutput {
  final List<OutputEvent> events = [];

  @override
  void output(OutputEvent event) => events.add(event);
}

LogSpyRuntime _on() => LogSpyRuntime.forTest(
      const LogSpyConfig(enabled: true, server: 'localhost:1'),
      activate: true,
    );

Future<void> _pump() => Future<void>.delayed(Duration.zero);

void main() {
  tearDown(LogSpyRuntime.reset);

  test('forwards logger events with mapped levels and calls inner', () async {
    final runtime = _on();
    final inner = _RecordingOutput();
    final logger = Logger(
      level: Level.all,
      printer: SimplePrinter(colors: false),
      output: LogSpyLogOutput(inner: inner),
    );

    logger.d('debug line');
    logger.i('info line');
    logger.w('warn line');
    logger.e('error line', error: StateError('boom'), stackTrace: StackTrace.current);
    await _pump();

    expect(inner.events, hasLength(4));
    final logs = runtime.store.logs;
    expect(logs, hasLength(4));
    expect(logs[0].level, LogSpyLevel.debug);
    expect(logs[0].source, LogSpySource.integration);
    expect(logs[0].sourceName, 'logger');
    expect(logs[1].level, LogSpyLevel.info);
    expect(logs[2].level, LogSpyLevel.warn);
    expect(logs[3].level, LogSpyLevel.error);
    expect(logs[3].stackTrace, isNotNull);
  });

  test('does nothing in LOGSPY when off, still calls inner', () async {
    final inner = _RecordingOutput();
    final logger = Logger(
      printer: SimplePrinter(colors: false),
      output: LogSpyLogOutput(inner: inner),
    );
    logger.i('still printed');
    await _pump();
    expect(inner.events, hasLength(1));
  });
}
