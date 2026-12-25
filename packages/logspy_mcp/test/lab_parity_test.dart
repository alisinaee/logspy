/// The scenario inputs and the Lab's answers that
/// `packages/logspy/test/lab_parity_test.dart` runs on the real SDK.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:logspy_mcp/src/lab.dart';
import 'package:logspy_mcp/src/lab_scenarios.dart';
import 'package:test/test.dart';

const _path = 'test/lab_parity.json';

const _everythingOff = {
  'print': false,
  'debugPrint': false,
  'errors': false,
  'network': false,
  'ioHttpClient': false,
  'routes': false,
  'storage': false,
};

const _strict = {
  'headers': ['x-internal-token', 'x-merchant-key'],
  'keys': ['iban', 'tenant_key', 'phone', 'customerPhone'],
  'patterns': ['phone', 'iran_national_id'],
};

// Name, the app's own limits, the server's settings, and the scenarios.
final List<(String, Map<String, Object?>?, Map<String, Object?>, List<String>?)>
_cases = [
  ('default settings', null, {}, null),
  ('strict privacy', null, {'privacy': _strict}, null),
  ('everything off', null, {'capture': _everythingOff}, null),
  (
    'debugPrint off',
    null,
    {
      'capture': {'debugPrint': false},
    },
    ['console-talker'],
  ),
  (
    'print off',
    null,
    {
      'capture': {'print': false},
    },
    ['console-talker'],
  ),
  ('dart:io off', {'ioHttpClient': false}, {}, ['noisy-endpoints']),
  (
    'small body limits and URL limits of app and server',
    {
      'urlLimits': {'/checkout': 60, '/export': 100000, '/sync': 3000},
    },
    {
      'privacy': {
        'maxBodyBytes': 1000,
        'bodyPreviewBytes': 200,
        'urlLimits': {'/export': 5000, '/kyc': 0, '/login': 40},
      },
    },
    null,
  ),
  (
    'no preview',
    null,
    {
      'privacy': {'maxBodyBytes': 100, 'bodyPreviewBytes': 0},
    },
    null,
  ),
  (
    'ignored URLs',
    {
      'ignoreUrls': ['/health'],
    },
    {
      'capture': {
        'ignoreUrls': ['/analytics', 'wss://', '/login'],
      },
    },
    null,
  ),
  (
    "app limits stricter than the server's",
    {
      'print': false,
      'storage': false,
      'maxBodyBytes': 300,
      'bodyPreviewBytes': 100,
      'redactBodyKeys': ['password', 'token', 'otp', 'email', 'tenant_key'],
    },
    {
      'capture': {'print': true, 'storage': true},
      'privacy': {
        'maxBodyBytes': 100000,
        'bodyPreviewBytes': 50000,
        'urlLimits': {'/api': 100000},
      },
    },
    null,
  ),
  ('history limit', null, {}, ['history-requests']),
  ('a socket that ends in a burst', null, {}, ['socket-burst']),
];

// More requests than the history holds messages.
final _history = LabScenario(
  const LabScenarioMeta(
    id: 'history-requests',
    title: 'History of requests',
    category: 'network',
    description: 'Only for the parity test.',
  ),
  const [
    LabSecret('early', 'Token of the first request', 'early_hist_1100'),
    LabSecret('late', 'Token of the last request', 'late_hist_2200'),
  ],
  () => [
    for (var i = 0; i < 1800; i++)
      LabRequest(
        'GET',
        'https://api.shop.test/items/$i'
            '${i == 0
                ? '?tag=early_hist_1100'
                : i == 1799
                ? '?tag=late_hist_2200'
                : ''}',
        responseBody: '{"i":$i}',
      ),
  ],
  away: true,
);

final _burst = LabScenario(
  const LabScenarioMeta(
    id: 'socket-burst',
    title: 'Socket burst',
    category: 'network',
    description: 'Only for the parity test.',
  ),
  const [LabSecret('token', 'Token past the limit', 'burst_end_9931')],
  () => [
    LabSocket('wss://chat.shop.test/socket', [
      for (var i = 0; i < 60; i++)
        (i, false, i == 59 ? 'token=burst_end_9931' : 'tick $i'),
    ]),
  ],
);

Map<String, Object?> _action(LabAction a) => switch (a) {
  LabRequest() => {
    'type': 'request',
    'method': a.method,
    'url': a.url,
    'headers': a.headers,
    'body': a.body,
    'responseHeaders': a.responseHeaders,
    'responseBody': a.responseBody,
    'io': a.io,
  },
  LabLog() => {
    'type': 'log',
    'source': a.source,
    'parts': a.parts,
    'tag': a.tag,
  },
  LabError() => {'type': 'error', 'message': a.message, 'stack': a.stack},
  LabRoute() => {
    'type': 'route',
    'operation': a.operation,
    'name': a.name,
    'address': a.address,
  },
  LabStored() => {'type': 'storage', 'key': a.key, 'value': a.value},
  LabSocket() => {
    'type': 'socket',
    'url': a.url,
    'messages': [
      for (final (at, sent, data) in a.messages) [at, sent, data],
    ],
  },
};

// A long body that repeats the one before it is written as `true`: gzip
// does not find a repeat that far back.
List<Object?> _shorten(List<Object?> actions) {
  Object? last;
  return [
    for (final a in actions.cast<Map<String, Object?>>())
      () {
        final body = a['responseBody'];
        if (body is! String || body.length < 4000) return a;
        final same = body == last;
        last = body;
        return same ? {...a, 'responseBody': true} : a;
      }(),
  ];
}

List<Object?> _full(List<Object?> actions) {
  Object? last;
  return [
    for (final a in actions.cast<Map<String, Object?>>())
      () {
        final body = a['responseBody'];
        if (body == true) return {...a, 'responseBody': last};
        if (body is String && body.length >= 4000) last = body;
        return a;
      }(),
  ];
}

// Equal items in a row are written once, with their number.
List<Object?> _runs(List<Object?> items) {
  final out = <Object?>[];
  String? last;
  for (final item in items) {
    final text = jsonEncode(item);
    if (text == last) {
      final run = out.last! as List;
      run[0] = (run[0] as int) + 1;
    } else {
      out.add([1, item]);
      last = text;
    }
  }
  return out;
}

void main() {
  test('the parity file is the Lab as it is now', () {
    final scenarios = [...labScenarioList, _history, _burst];
    final inputs = {
      for (final s in scenarios)
        s.meta.id: {
          'away': s.away,
          'secrets': [
            for (final x in s.secrets) {'id': x.id, 'value': x.value},
          ],
          'actions': [for (final a in s.actions()) _action(a)],
        },
    };
    final cases = [
      for (final (name, app, settings, ids) in _cases)
        {
          'name': name,
          'app': app,
          'settings': settings,
          'results': {
            for (final s in scenarios)
              if (ids?.contains(s.meta.id) ?? labScenarioList.contains(s))
                s.meta.id: () {
                  final trace = labTrace(s, app: app, settings: settings);
                  return {
                    'items': _runs(trace['items']! as List),
                    'secrets': {
                      for (final x in trace['secrets']! as List)
                        (x as Map)['id']: x['status'],
                    },
                  };
                }(),
          },
        },
    ];
    final file = File(_path);
    if (Platform.environment['LOGSPY_UPDATE_GOLDEN'] == '1') {
      // Long inputs are repetitive, so they are kept compressed.
      final packed = {
        for (final e in inputs.entries)
          e.key: {
            ...e.value,
            'actions': () {
              final short = _shorten(e.value['actions']! as List<Object?>);
              final text = jsonEncode(short);
              return text.length < 4000
                  ? short
                  : base64Encode(gzip.encode(utf8.encode(text)));
            }(),
          },
      };
      file.writeAsStringSync(
        '${const JsonEncoder.withIndent(' ').convert({'scenarios': packed, 'cases': cases})}\n',
      );
    }
    final golden = jsonDecode(file.readAsStringSync()) as Map;
    final stored = golden['scenarios'] as Map;
    for (final e in inputs.entries) {
      var actions = (stored[e.key] as Map)['actions'];
      if (actions is String) {
        actions = jsonDecode(utf8.decode(gzip.decode(base64Decode(actions))));
      }
      expect(
        _full(actions as List<Object?>),
        jsonDecode(jsonEncode(e.value['actions'])),
        reason: e.key,
      );
    }
    expect(golden['cases'], jsonDecode(jsonEncode(cases)));
  });
}
