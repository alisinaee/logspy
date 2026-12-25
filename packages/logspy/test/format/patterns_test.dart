import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/format/patterns.dart';

import 'vectors.dart';

final List<String> _names = [
  ...LogSpyCapture.defaultRedactedBodyKeys,
  ...LogSpyCapture.defaultRedactedHeaders,
];

String _run(String text, [Set<LogSpyPattern> more = const {}]) =>
    applyPatterns(text, {...LogSpyCapture.defaultRedactPatterns, ...more}, _names);

void main() {
  group('shared vectors', () {
    final vectors = (jsonDecode(patternVectors) as List).cast<Map<String, Object?>>();
    for (var i = 0; i < vectors.length; i++) {
      final vector = vectors[i];
      final enable = (vector['enable'] as List? ?? const []).cast<String>();
      test('$i: ${vector['in']}', () {
        final more = {
          for (final p in LogSpyPattern.values)
            if (enable.contains(p.id)) p,
        };
        final out = _run(vector['in']! as String, more);
        expect(out, vector['out']);
        // What was hidden once stays as it is.
        expect(_run(out, more), out);
      });
    }
  });

  group('shared vectors for the parts of a call', () {
    final vectors = (jsonDecode(partVectors) as List).cast<Map<String, Object?>>();
    for (var i = 0; i < vectors.length; i++) {
      final vector = vectors[i];
      // printf placeholders are for the web SDK.
      if (vector['web'] == true) continue;
      test('$i: ${vector['in']}', () {
        final parts = (vector['in']! as List).cast<Object?>();
        const on = LogSpyCapture.defaultRedactPatterns;
        // As emitLog does: the parts first, then each text on its own.
        final out = [
          for (final p in hideSplitParts(parts, on, _names))
            p is String ? applyPatterns(p, on, _names) : p,
        ];
        expect(out, vector['out']);
      });
    }
  });

  test('no patterns, no changes', () {
    const text = 'password=abc Bearer abc123DEF456';
    expect(applyPatterns(text, const {}, _names), text);
  });

  test('a data URL is left alone', () {
    const url = 'data:image/png;base64,AAAA/4111111111111111/AAAA';
    expect(_run(url), url);
    expect(_run('see $url password=x'), 'see $url password=<redacted>');
  });

  test('names with a dot, a value in braces, and names the app adds', () {
    expect(_run('auth.token=abc def'), 'auth.token=<redacted> def');
    expect(_run('{password: {a: 1, b: [2]}, n: 1}'), '{password: <redacted>, n: 1}');
    expect(applyPatterns('IBAN: x1', LogSpyCapture.defaultRedactPatterns, ['iban']),
        'IBAN: <redacted>');
  });

  test('a JWT without a signature and one that is encrypted', () {
    expect(_run('a eyJhIjoxfQ.eyJiIjoyfQ. b'), 'a <redacted> b');
    expect(_run('eyJhIjoxfQ.eyJiIjoyfQ.aXY.Y3Q.dGFn'), '<redacted>');
  });

  test('a card next to other numbers', () {
    expect(_run('1766640000000 4111111111111111'), '1766640000000 <redacted>');
  });

  // Each of these would take minutes if a pattern read the text more than a few
  // times. The times are printed for the report.
  final all = LogSpyPattern.values.toSet();
  const size = 2 * 1024 * 1024;
  String fill(String unit) => (unit * (size ~/ unit.length + 1)).substring(0, size);
  for (final MapEntry(:key, :value) in {
    'JSON': fill('{"id":12345,"name":"item","at":"2026-01-01T10:20:30","token":"abc"},'),
    'digits': fill('1234567890'),
    'digit groups': fill('1234 5678-'),
    'one word': fill('a'),
    'blanks and separators': fill('  :  = '),
    'JWT starts': fill('eyJ'),
    'JWT dots': fill('eyJa.eyJ'),
    'schemes': fill('Bearer '),
    'addresses': fill('://a:b'),
    'open braces': fill('token: {'),
    'backslashes': fill(r'token:\'),
  }.entries) {
    test('2 MB of $key takes well under a few seconds', () {
      final watch = Stopwatch()..start();
      applyPatterns(value, all, _names);
      // ignore: avoid_print
      print('patterns, 2 MB of $key: ${watch.elapsedMilliseconds} ms');
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
    });
  }
}
