import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/model/entries.dart';

void main() {
  tearDown(LogSpyRuntime.reset);

  test('LogSpy.run records an uncaught async error once and passes it on', () async {
    final forwarded = <Object>[];
    final error = StateError('late failure');
    await runZonedGuarded(
      () async {
        unawaited(
          LogSpy.run(() {
            Future<void>.delayed(Duration.zero, () => throw error);
          }, config: const LogSpyConfig(enabled: true, server: 'localhost:1')),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
      },
      (e, _) => forwarded.add(e),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(forwarded, [error], reason: 'the parent zone still gets it');
    final logs = LogSpyRuntime.instance!.store.logs
        .where((l) => l.source == LogSpySource.uncaughtError)
        .toList();
    expect(logs, hasLength(1));
    expect(logs.single.text, contains('late failure'));
  });

  test('onError receives uncaught errors instead of the parent zone', () async {
    final parent = <Object>[];
    final handled = <Object>[];
    await runZonedGuarded(
      () async {
        unawaited(
          LogSpy.run(
            () {
              Future<void>.delayed(Duration.zero, () => throw StateError('to sentry'));
            },
            config: const LogSpyConfig(enabled: true, server: 'localhost:1'),
            onError: (e, _) => handled.add(e),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
      },
      (e, _) => parent.add(e),
    );
    expect(handled, hasLength(1));
    expect(parent, isEmpty);
    expect(
      LogSpyRuntime.instance!.store.logs.where((l) => l.source == LogSpySource.uncaughtError),
      hasLength(1),
    );
  });

  test('onError also works when LOGSPY is off', () async {
    final handled = <Object>[];
    await LogSpy.run(
      () {
        Future<void>.delayed(Duration.zero, () => throw StateError('off'));
      },
      config: LogSpyConfig.disabled,
      onError: (e, _) => handled.add(e),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(handled, hasLength(1));
  });

  test('LogSpy.run does nothing extra when LOGSPY is off', () async {
    final forwarded = <Object>[];
    await runZonedGuarded(
      () async {
        await LogSpy.run(() {
          Future<void>.delayed(Duration.zero, () => throw StateError('off'));
        }, config: LogSpyConfig.disabled);
        await Future<void>.delayed(const Duration(milliseconds: 20));
      },
      (e, _) => forwarded.add(e),
    );
    expect(forwarded, hasLength(1));
    expect(LogSpy.isEnabled, isFalse);
  });
}
