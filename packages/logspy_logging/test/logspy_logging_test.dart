import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/model/entries.dart';
import 'package:logspy_logging/logspy_logging.dart';

LogSpyRuntime _on() => LogSpyRuntime.forTest(
      const LogSpyConfig(enabled: true, server: 'localhost:1'),
      activate: true,
    );

Future<void> _pump() => Future<void>.delayed(Duration.zero);

void main() {
  tearDown(LogSpyRuntime.reset);

  test('forwards records with mapped levels and logger name tag', () async {
    final runtime = _on();
    final logger = Logger.detached('auth')..level = Level.ALL;
    final link = LogSpyLogging.attach(logger);
    addTearDown(link.detach);

    logger.fine('checking token');
    logger.info('signed in');
    logger.warning('slow refresh');
    logger.severe('failed', StateError('denied'), StackTrace.current);
    await _pump();

    final logs = runtime.store.logs;
    expect(logs, hasLength(4));
    expect(logs[0].level, LogSpyLevel.debug);
    expect(logs[0].tag, 'auth');
    expect(logs[0].source, LogSpySource.integration);
    expect(logs[0].sourceName, 'logging');
    expect(logs[1].level, LogSpyLevel.info);
    expect(logs[2].level, LogSpyLevel.warn);
    expect(logs[3].level, LogSpyLevel.error);
    expect(logs[3].stackTrace, isNotNull);
  });

  test('attach twice returns same link and detach stops forwarding', () async {
    final runtime = _on();
    final logger = Logger.detached('cache');
    final first = LogSpyLogging.attach(logger);
    final second = LogSpyLogging.attach(logger);
    expect(first, same(second));

    logger.info('one');
    await _pump();
    first.detach();
    logger.info('two');
    await _pump();
    expect(runtime.store.logs, hasLength(1));
  });
}
