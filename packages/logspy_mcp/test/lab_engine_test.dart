import 'dart:convert';
import 'dart:io';

import 'package:logspy_mcp/src/lab.dart';
import 'package:logspy_mcp/src/rules/capture.dart';
import 'package:logspy_mcp/src/rules/patterns.dart';
import 'package:test/test.dart';

/// The same results from the compiled JavaScript are checked by
/// `server/src/pages/Lab/simulator.selftest.mjs`.
const goldenPath = 'test/lab_golden.json';

/// Inputs whose whole results are kept in [goldenPath].
final Map<String, Map<String, Object?>> cases = {
  'defaults': {'draft': <String, Object?>{}},
  'strict draft against published': {
    'draft': {
      'privacy': {
        'headers': ['x-internal-token', 'x-merchant-key'],
        'keys': ['iban', 'tenant_key', 'phone', 'customerPhone'],
        'patterns': ['phone', 'iran_national_id'],
        'maxBodyBytes': 100000,
        'bodyPreviewBytes': 2000,
      },
      'capture': {
        'debugPrint': false,
        'ignoreUrls': ['/health', 'wss://'],
      },
      'tracking': {'mode': 'on-demand'},
    },
    'published': <String, Object?>{},
    'app': {'storage': false, 'ioHttpClient': false},
  },
  "a URL limit cannot raise the app's own limit": {
    'app': {'maxBodyBytes': 20},
    'draft': {
      'privacy': {
        'urlLimits': {'/x': 1000},
      },
    },
    'custom': {
      'type': 'request',
      'method': 'POST',
      'url': 'https://api.shop.test/x',
      'body': 'abcdefghij' * 50,
    },
  },
  'own console line': {
    'draft': <String, Object?>{},
    'custom': {
      'type': 'console',
      'line': 'new_password=abc12 sent',
      'secrets': ['abc12', 'not in it'],
    },
  },
};

Map<String, Object?> _run(Map<String, Object?> input) =>
    jsonDecode(jsonEncode(runLab(input))) as Map<String, Object?>;

Map<String, Object?> _first(Map<String, Object?> result) =>
    ((result['scenarios']! as List).single as Map)['draft']
        as Map<String, Object?>;

void main() {
  test('results match the golden file', () {
    final actual = [
      for (final e in cases.entries)
        {'name': e.key, 'input': e.value, 'result': _run(e.value)},
    ];
    if (Platform.environment['LOGSPY_UPDATE_GOLDEN'] == '1') {
      File(goldenPath).writeAsStringSync(
        '${const JsonEncoder.withIndent(' ').convert(actual)}\n',
      );
    }
    final golden = jsonDecode(File(goldenPath).readAsStringSync()) as List;
    expect(golden.map((c) => (c as Map)['name']), cases.keys);
    for (var i = 0; i < actual.length; i++) {
      expect(actual[i], golden[i], reason: '${actual[i]['name']}');
    }
  });

  test('a name with a prefix hides its value, as on the device', () {
    final run = _first(
      _run({
        'draft': <String, Object?>{},
        'custom': {
          'type': 'console',
          'line': 'new_password=abc',
          'secrets': ['abc'],
        },
      }),
    );
    expect((run['secrets']! as List).single, containsPair('status', 'hidden'));
  });

  test('a 1.5 MB body is kept whole by default', () {
    final run = _first(
      _run({
        'draft': <String, Object?>{},
        'custom': {
          'type': 'request',
          'url': 'https://api.shop.test/big',
          'responseBody': 'a' * (1500 * 1024),
        },
      }),
    );
    expect(run['cut'], 0);
    expect(run['bytesAfter'], greaterThan(1500 * 1024));
  });

  test('a value beyond the cut is not sent', () {
    final run = _first(
      _run({
        'draft': <String, Object?>{},
        'scenarios': ['big-upload'],
      }),
    );
    expect(
      [for (final s in run['secrets']! as List) (s as Map)['status']],
      [labVisible, labNotSent],
    );
  });

  test('bad input is a readable error', () {
    for (final input in <Map<String, Object?>>[
      {
        'scenarios': ['nope'],
      },
      {
        'app': {'typo': 1},
      },
      {
        'custom': {'type': 'nope'},
      },
      {
        'custom': {'type': 'request'},
      },
      {'draft': 3},
    ]) {
      expect(() => runLab(input), throwsA(isA<LabException>()));
    }
  });

  group('shared test vectors against the copied rules', () {
    final names = [
      ...LogSpyCapture.defaultRedactedBodyKeys,
      ...LogSpyCapture.defaultRedactedHeaders,
    ];
    Object? read(String file) =>
        jsonDecode(File('../logspy/test/format/$file').readAsStringSync());

    test('vectors.json', () {
      for (final v in read('vectors.json')! as List) {
        final map = v as Map;
        final on = {
          ...LogSpyCapture.defaultRedactPatterns,
          for (final p in LogSpyPattern.values)
            if ((map['enable'] as List? ?? const []).contains(p.id)) p,
        };
        final out = applyPatterns(map['in'] as String, on, names);
        expect(out, map['out'], reason: '${map['in']}');
        expect(applyPatterns(out, on, names), out, reason: '${map['in']}');
      }
    });

    test('vectors_parts.json', () {
      const on = LogSpyCapture.defaultRedactPatterns;
      for (final v in read('vectors_parts.json')! as List) {
        final map = v as Map;
        if (map['web'] == true) continue;
        final out = [
          for (final p in hideSplitParts(map['in'] as List, on, names))
            p is String ? applyPatterns(p, on, names) : p,
        ];
        expect(out, map['out'], reason: '${map['in']}');
      }
    });
  });
}
