import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/format/scrubber.dart';

void main() {
  final rules = LogSpyScrubber(const LogSpyCapture());

  test('a header named like a secret body field is hidden', () {
    final out = rules.headers(const [
      MapEntry('Token', 'abc'),
      MapEntry('accessToken', 'abc'),
      MapEntry('password', ''),
      MapEntry('Accept', 'application/json'),
    ]);
    expect(out.map((h) => '${h.key}=${h.value}'), [
      'Token=<redacted>',
      'accessToken=<redacted>',
      'password=',
      'Accept=application/json',
    ]);
  });

  test('also in a message that was kept before the rules came', () {
    expect(
      rules.wire({
        'requestHeader': [
          ['token', 'abc'],
          ['accept', 'text/plain'],
        ],
      }),
      {
        'requestHeader': [
          ['token', '<redacted>'],
          ['accept', 'text/plain'],
        ],
      },
    );
  });
}
