import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/model/entries.dart';
import 'package:logspy_riverpod/logspy_riverpod.dart';
import 'package:riverpod/riverpod.dart';

final _count = StateProvider<int>((ref) => 0, name: 'count');
final _broken = Provider<int>((ref) => throw StateError('nope'), name: 'broken');

LogSpyRuntime _on() => LogSpyRuntime.forTest(
      const LogSpyConfig(enabled: true, server: 'localhost:1'),
      activate: true,
    );

Future<void> _pump() => Future<void>.delayed(Duration.zero);

void main() {
  tearDown(LogSpyRuntime.reset);

  test('logs add, update, error and dispose', () async {
    final runtime = _on();
    final container = ProviderContainer(observers: const [LogSpyProviderObserver()]);

    container.read(_count.notifier).state = 2;
    expect(() => container.read(_broken), throwsStateError);
    container.dispose();
    await _pump();

    final logs = runtime.store.logs;
    expect(logs.any((l) => l.tag == 'riverpod:count' && l.text.contains('added')), isTrue);
    expect(logs.any((l) => l.tag == 'riverpod:count' && l.text.contains('updated')), isTrue);
    expect(
      logs.any(
        (l) => l.tag == 'riverpod:broken' && l.level == LogSpyLevel.error && l.stackTrace != null,
      ),
      isTrue,
    );
    expect(logs.any((l) => l.tag == 'riverpod:count' && l.text.contains('disposed')), isTrue);
    expect(logs.every((l) => l.source == LogSpySource.integration), isTrue);
    expect(logs.every((l) => l.sourceName == 'riverpod'), isTrue);
  });
}
