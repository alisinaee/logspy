import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy_drift/logspy_drift.dart';

class _FakeExecutor extends Fake implements QueryExecutor {
  @override
  Future<List<Map<String, Object?>>> runSelect(String statement, List<Object?> args) async => [
        {'id': 1},
      ];
}

void main() {
  tearDown(LogSpyRuntime.reset);

  test('logs SQL statements executed through Drift interceptor', () async {
    final runtime = LogSpyRuntime.forTest(
      const LogSpyConfig(enabled: true, server: 'localhost:1'),
      activate: true,
    );
    final interceptor = LogSpyDriftInterceptor();
    final rows = await interceptor.runSelect(_FakeExecutor(), 'SELECT 1', const []);
    await Future<void>.delayed(Duration.zero);

    expect(rows, hasLength(1));
    final log = runtime.store.logs.single;
    expect(log.tag, 'drift');
    expect(log.sourceName, 'drift');
    expect(log.text, contains('SELECT 1'));
  });
}
