import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/format/redact.dart';

void main() {
  test('redacts listed names case-insensitively and keeps the key spelling', () {
    final out = redactHeaders(
      const [
        MapEntry('Authorization', 'Bearer abc'),
        MapEntry('COOKIE', 'a=b'),
        MapEntry('Accept', 'application/json'),
      ],
      LogSpyCapture.defaultRedactedHeaders,
    );
    expect(out.map((e) => '${e.key}=${e.value}'), [
      'Authorization=<redacted>',
      'COOKIE=<redacted>',
      'Accept=application/json',
    ]);
  });

  test('default set covers the usual secrets', () {
    expect(
      LogSpyCapture.defaultRedactedHeaders,
      containsAll(['authorization', 'proxy-authorization', 'cookie', 'set-cookie', 'x-api-key']),
    );
  });

  test('custom names and an empty list', () {
    expect(redactHeaders(const [MapEntry('X-Token', 't')], {'x-token'}).single.value, '<redacted>');
    expect(redactHeaders(const [MapEntry('Authorization', 't')], {}).single.value, 't');
    expect(redactHeaders(const [], {'a'}), isEmpty);
  });
}
