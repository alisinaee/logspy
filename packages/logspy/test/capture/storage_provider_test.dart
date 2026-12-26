import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/integration.dart';
import 'package:logspy/src/capture/storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeStorageProvider implements LogSpyStorageProvider {
  _FakeStorageProvider({
    required this.id,
    required this.label,
    required this.values,
    this.shouldThrow = false,
  });

  @override
  final String id;

  @override
  final String label;

  final Map<String, Object?> values;
  final bool shouldThrow;

  @override
  Future<Map<String, Object?>> read() async {
    if (shouldThrow) throw StateError('boom');
    return values;
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'theme': 'dark', 'api_key': 'legacy-secret'});
    clearStorageProviders();
  });

  tearDown(clearStorageProviders);

  test('reads registered storage providers and redacts secrets', () async {
    LogSpyIntegration.registerStorageProvider(
      _FakeStorageProvider(
        id: 'hive',
        label: 'Hive',
        values: {
          'username': 'ali',
          'userToken': 'super-secret-token',
          'logspy.internal': 'hidden',
          'profile': '{"email":"a@b.com","password":"pw"}',
        },
      ),
    );

    final result = await readStorage(redactKeys: {'token', 'password', 'api_key'});
    final rows = (result['data']! as List).cast<Map<String, String>>();
    final map = {for (final r in rows) r['name']!: r['value']!};

    expect(map['theme'], 'dark');
    expect(map['api_key'], '<redacted>');
    expect(map['[Hive] username'], 'ali');
    expect(map['[Hive] userToken'], '<redacted>');
    expect(map['[Hive] logspy.internal'], isNull);
    expect(map['[Hive] profile'], contains('<redacted>'));
    expect(map['[Hive] profile'], isNot(contains('"pw"')));
  });

  test('isolates failing providers and supports unregister', () async {
    LogSpyIntegration.registerStorageProvider(
      _FakeStorageProvider(id: 'broken', label: 'Broken', values: {}, shouldThrow: true),
    );
    LogSpyIntegration.registerStorageProvider(
      _FakeStorageProvider(id: 'ok', label: 'OK', values: {'hello': 'world'}),
    );

    var rows =
        ((await readStorage(redactKeys: const {}))['data']! as List).cast<Map<String, String>>();
    var map = {for (final r in rows) r['name']!: r['value']!};
    expect(map['theme'], 'dark');
    expect(map['[OK] hello'], 'world');

    LogSpyIntegration.unregisterStorageProvider('ok');
    rows = ((await readStorage(redactKeys: const {}))['data']! as List).cast<Map<String, String>>();
    map = {for (final r in rows) r['name']!: r['value']!};
    expect(map['[OK] hello'], isNull);
  });
}
