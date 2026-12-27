import 'package:logspy_core/logspy_core.dart';
import 'package:test/test.dart';

void main() {
  test('scrubs headers, JWT/Bearer patterns, and nested JSON keys', () {
    const scrubber = LogSpyCoreScrubber();
    final safeHeaders = scrubber.headers({
      'Authorization': 'Bearer secret-token',
      'X-LogSpy-Key': 'proj-key',
      'Content-Type': 'application/json',
    });
    expect(safeHeaders['Authorization'], '<redacted>');
    expect(safeHeaders['X-LogSpy-Key'], '<redacted>');
    expect(safeHeaders['Content-Type'], 'application/json');

    final safeJson = scrubber.json({
      'user': {'name': 'Ali', 'accessToken': 'abc', 'password': 'pw'},
      'note': 'Bearer mytoken',
    }) as Map<String, Object?>;
    final user = safeJson['user'] as Map<String, Object?>;
    expect(user['name'], 'Ali');
    expect(user['accessToken'], '<redacted>');
    expect(user['password'], '<redacted>');
    expect(safeJson['note'], 'Bearer <redacted>');
  });

  test('buffers Wire Protocol v1 console envelopes only when enabled', () {
    final off = LogSpyCoreClient(
      const LogSpyCoreConfig(enabled: false, server: 'localhost:6752'),
    );
    off.log('ignored');
    expect(off.messages, isEmpty);

    final on = LogSpyCoreClient(
      const LogSpyCoreConfig(enabled: true, server: 'localhost:6752'),
      maxEntries: 2,
    );
    on.log('one', level: LogSpyCoreLevel.info, tag: 'server');
    on.log('two');
    on.log('three');
    expect(on.messages, hasLength(2));
  });
}
