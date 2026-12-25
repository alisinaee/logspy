/// The LOGSPY Lab: what a device would send for a scenario, under the app's
/// limits and the server's settings. Every rule is the device's own, copied
/// into `rules/` and `device/` by `tool/gen_settings.dart`.
///
/// Pure Dart with no I/O, so the web Lab runs it compiled to JavaScript.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'lab_scenarios.dart';
import 'rules/atoms.dart';
import 'rules/body_limit.dart';
import 'rules/body_read.dart';
import 'rules/capture.dart';
import 'rules/history.dart';
import 'rules/merge.dart';
import 'rules/redact_body.dart';
import 'rules/messages.dart';
import 'rules/scrubber.dart';
import 'rules/socket_text.dart';
import 'rules/storage_value.dart';
import 'rules/text.dart';

export 'lab_scenarios.dart' show LabScenarioMeta, labScenarios;

/// Input the Lab cannot use.
class LabException implements Exception {
  /// Creates it.
  LabException(this.message);

  /// Why.
  final String message;

  @override
  String toString() => message;
}

/// A secret is in what is sent.
const String labVisible = 'visible';

/// A secret was replaced before sending.
const String labHidden = 'hidden';

/// The part with the secret never leaves the device.
const String labNotSent = 'not sent';

const _appSwitches = [
  'print',
  'debugPrint',
  'errors',
  'network',
  'ioHttpClient',
  'routes',
  'storage',
];
const _appLists = [
  'ignoreUrls',
  'redactHeaders',
  'redactBodyKeys',
  'redactQueryParams',
  'redactPatterns',
];

/// The `LogSpyCapture` of an app, from JSON with the same field names. Null is
/// an app that sets nothing.
LogSpyCapture labAppCapture(Object? app) {
  if (app == null) return const LogSpyCapture();
  final map = _object(app, 'app');
  const d = LogSpyCapture();
  for (final key in map.keys) {
    if (!_appSwitches.contains(key) &&
        !_appLists.contains(key) &&
        !const [
          'maxBodyBytes',
          'bodyPreviewBytes',
          'urlLimits',
        ].contains(key)) {
      throw LabException('Unknown app limit "$key".');
    }
  }
  bool flag(String key) {
    final v = map[key];
    if (v == null) return true;
    if (v is! bool) throw LabException('app.$key must be true or false.');
    return v;
  }

  int bytes(Object? v, String key, int fallback) {
    if (v == null) return fallback;
    if (v is! int || v < 0) {
      throw LabException('app.$key must be a number of bytes.');
    }
    return v;
  }

  Set<String> names(String key, Set<String> fallback) {
    final v = map[key];
    if (v == null) return fallback;
    if (v is! List || v.any((e) => e is! String)) {
      throw LabException('app.$key must be a list of texts.');
    }
    return v.cast<String>().toSet();
  }

  final patterns = names('redactPatterns', {
    for (final p in d.redactPatterns) p.id,
  });
  final unknown = patterns.difference({
    for (final p in LogSpyPattern.values) p.id,
  });
  if (unknown.isNotEmpty) {
    throw LabException('Unknown pattern "${unknown.first}".');
  }
  final limits =
      map['urlLimits'] == null
          ? const <String, Object?>{}
          : _object(map['urlLimits'], 'app.urlLimits');
  return LogSpyCapture(
    print: flag('print'),
    debugPrint: flag('debugPrint'),
    errors: flag('errors'),
    network: flag('network'),
    ioHttpClient: flag('ioHttpClient'),
    routes: flag('routes'),
    storage: flag('storage'),
    ignoreUrls: names('ignoreUrls', const {}).toList(),
    redactHeaders: names('redactHeaders', d.redactHeaders),
    redactBodyKeys: names('redactBodyKeys', d.redactBodyKeys),
    redactQueryParams: names('redactQueryParams', d.redactQueryParams),
    redactPatterns: {
      for (final p in LogSpyPattern.values)
        if (patterns.contains(p.id)) p,
    },
    maxBodyBytes: bytes(map['maxBodyBytes'], 'maxBodyBytes', d.maxBodyBytes),
    bodyPreviewBytes: bytes(
      map['bodyPreviewBytes'],
      'bodyPreviewBytes',
      d.bodyPreviewBytes,
    ),
    urlLimits: {
      for (final e in limits.entries)
        e.key: bytes(e.value, 'urlLimits.${e.key}', 0),
    },
  );
}

/// What the device captures with the app's [app] limits and the server's
/// [settings], as the device merges them.
LogSpyCapture labCapture(LogSpyCapture app, Object? settings) {
  final map = settings == null ? const {} : _object(settings, 'settings');
  return mergeCaptureRules(
    app,
    privacy: LogSpyRemotePrivacy.parse(map['privacy']),
    capture: LogSpyRemoteCapture.parse(map['capture']),
  );
}

/// Runs the Lab.
///
/// [input] has `draft` (server settings, nested as the server stores them),
/// optionally `published` to compare with, `app` (the app's own limits),
/// `scenarios` (ids; all when missing) and `custom` (the user's own sample,
/// which alone runs unless `scenarios` names others too).
Map<String, Object?> runLab(Map<String, Object?> input) {
  final app = labAppCapture(input['app']);
  final custom =
      input['custom'] == null
          ? null
          : _customScenario(_object(input['custom'], 'custom'));
  final asked = input['scenarios'];
  if (asked != null && asked is! List) {
    throw LabException('scenarios must be a list of ids.');
  }
  final List<LabScenario> scenarios;
  if (asked == null) {
    scenarios = custom == null ? labScenarioList : [custom];
  } else {
    scenarios = [
      for (final id in asked as List)
        if (id == 'custom' && custom != null)
          custom
        else
          labScenarioList.firstWhere(
            (s) => s.meta.id == id,
            orElse:
                () =>
                    throw LabException(
                      'Unknown scenario "$id". Choose one of: '
                      '${labScenarios.map((s) => s.id).join(', ')}, or all.',
                    ),
          ),
    ];
  }
  final compare = input.containsKey('published');
  return {
    'scenarios': [
      for (final s in scenarios)
        () {
          final draft = _run(s, app, input['draft']);
          final published = compare ? _run(s, app, input['published']) : null;
          return {
            ...s.meta.toJson(),
            'draft': draft,
            if (published != null) ...{
              'published': published,
              'changed': jsonEncode(draft) != jsonEncode(published),
            },
          };
        }(),
    ],
  };
}

Map<String, Object?> _object(Object? value, String name) {
  if (value is! Map) throw LabException('$name must be a JSON object.');
  return {for (final e in value.entries) '${e.key}': e.value};
}

LabScenario _customScenario(Map<String, Object?> custom) {
  String text(String key, [String fallback = '']) {
    final v = custom[key];
    if (v == null) return fallback;
    if (v is! String) throw LabException('custom.$key must be a text.');
    return v;
  }

  Map<String, String> headers(String key) => {
    if (custom[key] != null)
      for (final e in _object(custom[key], 'custom.$key').entries)
        e.key.toLowerCase(): '${e.value}',
  };

  final type = text('type', 'console');
  final actions = <LabAction>[];
  switch (type) {
    case 'console':
      final source = text('source', 'print');
      actions.add(LabLog(source, [text('line')]));
    case 'error':
      actions.add(LabError(text('message'), text('stack')));
    case 'request':
      final url = text('url');
      final parsed = Uri.tryParse(url);
      if (url.isEmpty || parsed == null) {
        throw LabException('custom.url must be a URL.');
      }
      final response = headers('responseHeaders');
      actions.add(
        LabRequest(
          text('method', 'GET').toUpperCase(),
          url,
          headers: headers('headers'),
          body: text('body'),
          responseHeaders: response,
          responseBody: text('responseBody'),
        ),
      );
    case 'storage':
      actions.add(LabStored(text('key', 'custom_key'), text('value')));
    case 'route':
      final path = text('path');
      actions.add(LabRoute('push', path, path));
    default:
      throw LabException(
        'custom.type must be console, request, error, storage or route.',
      );
  }
  final secrets = custom['secrets'] ?? const <Object?>[];
  if (secrets is! List) throw LabException('custom.secrets must be a list.');
  var n = 0;
  return LabScenario(
    const LabScenarioMeta(
      id: 'custom',
      title: 'Your sample',
      category: 'custom',
      description: 'What the device would send for your own data.',
    ),
    [
      for (final value in secrets)
        if ('$value'.isNotEmpty)
          LabSecret('value_${++n}', 'Your value $n', '$value'),
    ],
    () => actions,
  );
}

/// One thing that would be sent, or was left out.
class _Item {
  _Item(this.kind, this.title, this.raw, {this.group});

  final String kind;
  String title;
  final String? group;

  /// The texts of the input, to know which secrets are in it.
  final List<String> raw;

  /// Every text of what goes to the panel.
  List<String> wire = const [];

  /// The same as people read it, without what a panel only gets on request.
  List<String> shown = const [];

  /// The messages the device keeps of it for a later panel, oldest first.
  List<Map<String, Object?>> frames = const [];

  /// Why it is not sent, or null when it is.
  String? reason;

  /// Why only a part is sent, or null.
  String? cut;

  /// The request as it would be sent again, from what the panel gets.
  String? curl;

  /// Bytes of each body, or of the text, that the panel gets.
  List<int> kept = const [];
}

/// The device with one capture config.
class _Device {
  _Device(this.capture) : rules = LogSpyScrubber(capture) {
    atoms = AtomEncoder(rules: () => rules);
  }

  final LogSpyCapture capture;
  final LogSpyScrubber rules;
  late final AtomEncoder atoms;

  // Large bodies repeat in a scenario.
  final Map<
    (String, int, int, String?),
    ({String? text, LogSpyCut? cut, bool over})
  >
  _bodies = {};

  List<_Item> run(LabScenario scenario) {
    final items = <_Item>[];
    for (final action in scenario.actions()) {
      switch (action) {
        case LabRequest():
          items.add(_request(action));
        case LabLog():
          items.add(_log(action));
        case LabError():
          items.add(_error(action));
        case LabRoute():
          items.add(_route(action));
        case LabStored():
          items.add(_stored(action));
        case LabSocket():
          items.addAll(_socket(action));
      }
    }
    if (scenario.away) _keepHistory(items);
    return items;
  }

  // The oldest messages go first when the history is full.
  void _keepHistory(List<_Item> items) {
    // One entry for each message; an item is lost with its last one.
    final kept = [
      for (final i in items)
        for (final f in i.frames) (i, f),
    ];
    final sizes = [for (final (_, f) in kept) historySizeOf(f)];
    var size = sizes.fold(0, (a, b) => a + b);
    var first = 0;
    while (historyOver(kept.length - first, size)) {
      size -= sizes[first];
      final (item, frame) = kept[first];
      first++;
      if (!identical(frame, item.frames.last)) continue;
      item
        ..reason =
            'Too old: the device keeps $logspyHistoryLimit messages or '
            '${logspyHistoryBudget ~/ (1024 * 1024)} million characters'
        ..wire = const []
        ..shown = const [];
    }
  }

  String? _ignored(String url) {
    for (final part in capture.ignoreUrls) {
      if (url.contains(part)) return part;
    }
    return null;
  }

  ({String? text, LogSpyCut? cut, bool over}) _body(
    String body,
    Uri url,
    LogSpyBodyLimit limit,
    String? contentType,
  ) {
    if (body.isEmpty) return (text: null, cut: null, over: false);
    return _bodies[(body, limit.max, limit.preview, contentType)] ??= readBody(
      utf8.encode(body),
      rules: rules,
      url: url,
      limit: limit,
      contentType: contentType,
    );
  }

  static String? _header(List<MapEntry<String, String>> headers, String name) {
    for (final h in headers) {
      if (h.key.toLowerCase() == name) return h.value;
    }
    return null;
  }

  _Item _request(LabRequest r) {
    final url = Uri.tryParse(r.url) ?? Uri();
    final item = _Item('request', '${r.method} ${url.path}', [
      r.url,
      ...r.headers.values,
      r.body,
      ...r.responseHeaders.values,
      r.responseBody,
    ], group: r.group);
    final part = _ignored(url.toString());
    item.reason =
        !capture.network
            ? 'capture.network is off'
            : r.io && !capture.ioHttpClient
            ? 'capture.ioHttpClient is off'
            : part != null
            ? 'Ignored URL "$part"'
            : null;
    if (item.reason != null) return item;
    final limit = LogSpyBodyLimit(capture, url.toString());
    final safeUrl = rules.url(url);
    final headers = rules.headers(r.headers.entries);
    final request = _body(
      r.body,
      safeUrl,
      limit,
      _header(headers, 'content-type'),
    );
    final answerHeaders = rules.headers(r.responseHeaders.entries);
    final type = _header(r.responseHeaders.entries.toList(), 'content-type');
    final answer = _body(
      r.responseBody,
      safeUrl,
      limit,
      type == null ? null : rules.patterns(type),
    );
    final noteOnly = answer.over && answer.cut == null;
    final response = noteOnly ? 'Exceed maximum limit' : answer.text;
    item
      ..title = '${r.method} ${safeUrl.path}'
      ..cut =
          request.cut?.label ??
          answer.cut?.label ??
          (request.over || answer.over
              ? 'Over the limit: a note is sent in place of the body'
              : null)
      ..shown = [
        '${r.method} $safeUrl',
        for (final h in headers) '${h.key}: ${h.value}',
        if (request.text != null) request.text!,
        if (answerHeaders.isNotEmpty) '--- response ---',
        for (final h in answerHeaders) '${h.key}: ${h.value}',
        if (response != null) response,
      ];
    item
      ..curl = _curl(r.method, '$safeUrl', headers, request.text)
      ..kept = [
        utf8Length(request.text ?? ''),
        noteOnly ? 0 : utf8Length(answer.text ?? ''),
      ]
      ..wire = item.shown
      ..frames = _requestFrames(
        r.method,
        '$safeUrl',
        [
          for (final h in headers) [h.key, h.value],
        ],
        request.text,
        [
          for (final h in answerHeaders) [h.key, h.value],
        ],
        noteOnly ? '' : answer.text ?? '',
        answer.cut?.label ?? (noteOnly ? 'Exceed maximum limit' : null),
      );
    return item;
  }

  // As the device sends a request: when it starts, when the answer's headers
  // arrive and when it is done, each with all that is known by then.
  List<Map<String, Object?>> _requestFrames(
    String method,
    String url,
    List<List<String>> headers,
    String? body,
    List<List<String>> answerHeaders,
    String response,
    String? reason,
  ) {
    Map<String, Object?> frame(int readyState) {
      final answered = readyState > 1;
      final done = readyState == 4;
      return broadcastFrame(
        makeMessage('network', {
          'id': '00000000000',
          'method': method,
          'url': url,
          'requestType': 'fetch',
          'requestHeader': headers,
          'requestPayload': body,
          'postData': body,
          'withCredentials': false,
          'status': answered ? 200 : 0,
          'statusText': answered ? 'OK' : 'Pending',
          'readyState': readyState,
          'response': done ? response : '',
          'responseReason': done ? reason : null,
          'responseType': 'text',
          'responseHeader': answered ? answerHeaders : null,
          'startTime': 1700000000000,
          'endTime': done ? 1700000000000 : 0,
          'costTime': 0,
          'lastEventId': '',
        }),
      );
    }

    return [frame(1), frame(2), frame(4)];
  }

  _Item _log(LabLog a) {
    final off = switch (a.source) {
      'print' => !capture.print,
      'debugPrint' => !capture.debugPrint,
      _ => false,
    };
    final item = _Item('console', a.source, [
      for (final p in a.parts) '$p',
    ], group: a.group);
    if (off) return item..reason = 'capture.${a.source} is off';
    return _emit(item, a.parts, a.tag, null);
  }

  _Item _error(LabError a) {
    final item = _Item('error', 'Uncaught error', [a.message, a.stack]);
    if (!capture.errors) return item..reason = 'capture.errors is off';
    return _emit(
      item,
      [redactUrlsInText(a.message, capture.redactQueryParams)],
      'uncaught',
      a.stack.isEmpty ? null : a.stack,
    );
  }

  // As LogSpyRuntime.emitLog builds a console message.
  _Item _emit(_Item item, List<Object?> parts, String? tag, String? stack) {
    final values = rules.parts(parts);
    final safeTag = tag == null ? null : wellFormed(rules.console(tag));
    final safeStack = stack == null ? null : rules.console(stack);
    final logs = [
      if (safeTag != null) atoms.encode('[$safeTag]', raw: true),
      for (final p in values)
        p is String ? atoms.encode(cleanPrinted(p)) : atoms.encode(p),
      if (safeStack != null) atoms.encode(safeStack, raw: true),
    ];
    final wire = <String>[];
    final opened = <String>[];
    for (final atom in logs) {
      wire.add('${atom['value']}');
      final id = atom['__atomId'];
      if (id is String) _open(id, '', opened);
    }
    return item
      ..kept = [wire.fold(0, (sum, t) => sum + utf8Length(t))]
      ..shown = [wire.join(' '), ...opened]
      ..wire = [...wire, ...opened]
      ..frames = [
        broadcastFrame(
          makeMessage('console', {
            'id': '00000000000',
            'logType': 'log',
            'logs': logs,
            'time': 1700000000000,
            'url': '',
          }),
        ),
      ];
  }

  // What a panel sees when it opens a logged object.
  void _open(String id, String path, List<String> out) {
    for (final e in atoms.detail(id).entries) {
      final atom = e.value! as Map<String, Object?>;
      if (e.key == 'runtimeType' || e.key == 'length') continue;
      final name = path.isEmpty ? e.key : '$path.${e.key}';
      out.add('$name: ${atom['value']}');
      final child = atom['__atomId'];
      if (child is String && out.length < 500) _open(child, name, out);
    }
  }

  _Item _route(LabRoute r) {
    final item = _Item('route', '${r.operation} route', [r.name, r.address]);
    if (!capture.routes) return item..reason = 'capture.routes is off';
    // The observer scrubs the name and path, and emitRoute does it again.
    final name = rules.text(rules.text(r.name));
    final address = rules.text(rules.text(r.address));
    final page = rules.text(r.address);
    final marker = atoms.encode(
      ['[ROUTE]', r.operation, 'page', name, address].join('\x1f'),
      raw: true,
    );
    item
      ..shown = ['${r.operation} $name $address']
      ..wire = ['${marker['value']}', page]
      ..frames = [
        broadcastFrame(
          makeMessage('console', {
            'logType': 'debug',
            'logs': [marker],
            'time': 1700000000000,
            'url': page,
          }),
        ),
      ];
    return item;
  }

  _Item _stored(LabStored a) {
    final item = _Item('storage', a.key, [a.value]);
    if (!capture.storage) return item..reason = 'capture.storage is off';
    if (a.key.startsWith('logspy.')) {
      return item..reason = "LOGSPY's own keys are never shared";
    }
    final names = capture.redactBodyKeys;
    final name = wellFormed(rules.patterns(a.key));
    final value = wellFormed(
      storedValue(
        a.key,
        a.value,
        SecretNames(names),
        names,
        rules,
        capture.redactor,
      ),
    );
    item
      ..title = name
      ..kept = [utf8Length(value)]
      ..shown = ['$name = $value']
      ..wire = [name, value];
    return item;
  }

  List<_Item> _socket(LabSocket s) {
    final url = Uri.tryParse(s.url) ?? Uri();
    final open = _Item('message', 'Connect ${url.path}', [s.url]);
    final part = _ignored(url.toString());
    final off =
        !capture.network
            ? 'capture.network is off'
            : part != null
            ? 'Ignored URL "$part"'
            : null;
    final address = rules.url(url);
    if (off != null) {
      open.reason = off;
    } else {
      open
        ..shown = ['$address']
        ..wire = ['$address']
        ..frames = [_socketFrame('$address', null)];
    }
    final items = [open];
    int? start;
    var count = 0;
    var skipped = 0;
    // The device says how many it left out, once a new second starts.
    void note() {
      if (skipped == 0) return;
      final text = '($skipped messages skipped)';
      skipped = 0;
      items.add(
        _Item('message', 'Skipped messages', const [])
          ..kept = [utf8Length(text)]
          ..shown = [text]
          ..wire = [text]
          ..frames = [_socketFrame('$address', text)],
      );
    }

    for (final (at, sent, data) in s.messages) {
      final direction = sent ? 'send' : 'receive';
      final item = _Item('message', direction, [data], group: direction);
      if (off != null) {
        items.add(item..reason = off);
        continue;
      }
      if (start == null || at - start >= 1000) {
        note();
        start = at;
        count = 0;
      }
      items.add(item);
      if (count >= socketMaxMessagesPerSecond) {
        skipped++;
        item.reason = 'Over $socketMaxMessagesPerSecond messages in one second';
        continue;
      }
      count++;
      final safe = socketMessageText(
        data,
        rules: rules,
        address: url.toString(),
        url: address,
      );
      if (safe.endsWith('(cut)') || safe.endsWith('over the limit)')) {
        item.cut = 'Message cut';
      }
      item
        ..kept = [utf8Length(safe)]
        ..shown = [safe]
        ..wire = [safe]
        ..frames = [_socketFrame('$address', safe)];
    }
    note();
    return items;
  }
}

// The row of a socket, with the message of this update.
Map<String, Object?> _socketFrame(String url, String? data) => broadcastFrame(
  makeMessage('network', {
    'id': '00000000000',
    'method': 'GET',
    'url': url,
    'requestType': 'websocket',
    'response': data == null ? null : {'type': 'receive', 'data': data},
  }),
);

String _curl(
  String method,
  String url,
  List<MapEntry<String, String>> headers,
  String? body,
) {
  String quoted(String text) => "'${text.replaceAll("'", r"'\''")}'";
  return [
    'curl -X ${RegExp(r'^[A-Z]+$').hasMatch(method) ? method : quoted(method)} '
        '${quoted(url)}',
    for (final h in headers) '-H ${quoted('${h.key}: ${h.value}')}',
    if (body != null && body.length <= 2000) '--data-raw ${quoted(body)}',
    if (body != null && body.length > 2000) '# body left out',
  ].join(' \\\n  ');
}

/// Measures and searches texts once each: a scenario repeats large bodies.
class _Texts {
  final Map<String, int> _sizes = {};
  final Map<String, int> _marks = {};
  final Map<(String, String), bool> _found = {};
  static final RegExp _mark = RegExp('<redacted>|%3Credacted%3E');

  int bytes(List<String> texts) =>
      texts.fold(0, (sum, t) => sum + (_sizes[t] ??= utf8Length(t)));

  int redactions(List<String> texts) => texts.fold(
    0,
    (sum, t) => sum + (_marks[t] ??= _mark.allMatches(t).length),
  );

  bool contains(List<String> texts, String secret) {
    final forms = {
      secret,
      Uri.encodeComponent(secret),
      Uri.encodeQueryComponent(secret),
    };
    return texts.any((t) => _found[(t, secret)] ??= forms.any(t.contains));
  }
}

// The same device with nothing hidden, to tell a hidden secret from one that
// was cut away.
LogSpyCapture _open(LogSpyCapture c) => LogSpyCapture(
  print: c.print,
  debugPrint: c.debugPrint,
  errors: c.errors,
  network: c.network,
  ioHttpClient: c.ioHttpClient,
  routes: c.routes,
  storage: c.storage,
  ignoreUrls: c.ignoreUrls,
  maxBodyBytes: c.maxBodyBytes,
  bodyPreviewBytes: c.bodyPreviewBytes,
  urlLimits: c.urlLimits,
  redactHeaders: const {},
  redactBodyKeys: const {},
  redactQueryParams: const {},
  redactPatterns: const {},
);

const int _previewHead = 700;
const int _previewTail = 200;

String _preview(List<String> texts) {
  final all = texts.join('\n');
  if (all.length <= _previewHead + _previewTail) return wellFormed(all);
  final left = all.length - _previewHead - _previewTail;
  return wellFormed(
    '${all.substring(0, _previewHead)}\n… $left more characters …\n'
    '${all.substring(all.length - _previewTail)}',
  );
}

// What became of each secret of [s].
List<Map<String, Object?>> _secrets(
  LabScenario s,
  LogSpyCapture capture,
  List<_Item> items,
  _Texts texts,
  List<String> notes,
) {
  List<_Item>? control;
  final secrets = <Map<String, Object?>>[];
  for (final secret in s.secrets) {
    var status = labNotSent;
    var found = false;
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (!texts.contains(item.raw, secret.value)) continue;
      found = true;
      if (item.reason != null) continue;
      if (texts.contains(item.wire, secret.value)) {
        status = labVisible;
        break;
      }
      if (item.cut != null) {
        control ??= _Device(_open(capture)).run(s);
        if (!texts.contains(control[i].wire, secret.value)) continue;
      }
      status = labHidden;
    }
    if (!found) notes.add('${secret.label} is not in the input.');
    secrets.add({'id': secret.id, 'label': secret.label, 'status': status});
  }
  return secrets;
}

/// Every item of [scenario] and what became of each secret, not grouped. The
/// parity test compares this with a running device.
Map<String, Object?> labTrace(
  LabScenario scenario, {
  Object? app,
  Object? settings,
}) {
  final capture = labCapture(labAppCapture(app), settings);
  final items = _Device(capture).run(scenario);
  return {
    'items': [
      for (final i in items)
        {
          'kind': i.kind,
          if (i.kind == 'storage') 'name': i.title,
          'sent': i.reason == null,
          if (i.reason == null) 'cut': i.cut != null,
          if (i.reason == null) 'bytes': i.kept,
        },
    ],
    'secrets': _secrets(scenario, capture, items, _Texts(), []),
  };
}

Map<String, Object?> _run(LabScenario s, LogSpyCapture app, Object? settings) {
  final capture = labCapture(app, settings);
  final items = _Device(capture).run(s);
  final texts = _Texts();
  final notes = <String>[];
  final secrets = _secrets(s, capture, items, texts, notes);
  if (!capture.errors && items.any((i) => i.kind == 'error')) {
    notes.add(
      'capture.errors is off: LOGSPY records no error entries. What the app or '
      'Flutter prints about an error is console output and follows '
      'capture.print and capture.debugPrint.',
    );
  }
  final tracking = settings is Map ? settings['tracking'] : null;
  if (tracking is Map && tracking['mode'] == 'on-demand') {
    notes.add(
      'On-demand tracking: nothing is sent until tracking is turned on for '
      'the device.',
    );
  }
  if (!s.away && items.length > logspyHistoryLimit) {
    notes.add(
      'A panel that joins later gets the last $logspyHistoryLimit messages.',
    );
  }

  // Items of one group and one outcome are listed once.
  final listed = <Map<String, Object?>>[];
  final groups = <(String, String?, bool), Map<String, Object?>>{};
  var sent = 0, dropped = 0, cut = 0, before = 0, after = 0, redactions = 0;
  for (final item in items) {
    final size = texts.bytes(item.raw);
    final sentSize = texts.bytes(item.shown);
    final isSent = item.reason == null;
    isSent ? sent++ : dropped++;
    if (isSent && item.cut != null) cut++;
    before += size;
    after += sentSize;
    redactions += texts.redactions(item.shown);
    final key =
        item.group == null
            ? null
            : (item.group!, item.reason, item.cut != null);
    final same = key == null ? null : groups[key];
    if (same != null) {
      same['count'] = (same['count']! as int) + 1;
      same['bytesBefore'] = (same['bytesBefore']! as int) + size;
      same['bytesAfter'] = (same['bytesAfter']! as int) + sentSize;
      continue;
    }
    final entry = <String, Object?>{
      'kind': item.kind,
      'title': item.group ?? item.title,
      'state': isSent ? 'sent' : 'dropped',
      if (item.reason != null) 'reason': item.reason,
      if (isSent && item.cut != null) 'cut': item.cut,
      'count': 1,
      'bytesBefore': size,
      'bytesAfter': sentSize,
      'raw': _preview([
        for (final t in item.raw)
          if (t.isNotEmpty) t.substring(0, math.min(t.length, 2000)),
      ]),
      'sent': _preview(item.shown),
      if (isSent && item.curl != null) 'curl': wellFormed(item.curl!),
    };
    if (key != null) groups[key] = entry;
    listed.add(entry);
  }
  return {
    'items': listed,
    'sent': sent,
    'dropped': dropped,
    'cut': cut,
    'bytesBefore': before,
    'bytesAfter': after,
    'redactions': redactions,
    'secrets': secrets,
    'notes': notes,
  };
}
