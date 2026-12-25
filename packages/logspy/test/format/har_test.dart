import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/format/har.dart';
import 'package:logspy/src/model/entries.dart';
import 'package:logspy/src/model/form_field.dart';
import 'package:logspy/src/model/websocket_entry.dart';

Map<String, dynamic> _log(Iterable<LogSpyNetworkEntry> entries) =>
    (jsonDecode(buildHar(entries)) as Map<String, dynamic>)['log'] as Map<String, dynamic>;

void main() {
  test('an empty log is still HAR 1.2', () {
    final log = _log([]);
    expect(log['version'], '1.2');
    expect((log['creator'] as Map)['name'], 'LOGSPY');
    expect(log['entries'], isEmpty);
  });

  test('a request has the required fields', () {
    final e = LogSpyNetworkEntry(
      id: '1',
      method: 'POST',
      url: Uri.parse('https://a.test/p?x=1&x=%zz&empty='),
      startTime: DateTime.utc(2026, 1, 2, 3, 4, 5),
      source: 'io',
      requestHeaders: [const MapEntry('content-type', 'application/json')],
      requestBody: '{"a":1}',
    )
      ..status = 201
      ..statusText = 'Created'
      ..readyState = 4
      ..endTime = DateTime.utc(2026, 1, 2, 3, 4, 6)
      ..contentType = 'application/json'
      ..responseBody = '{"b":2}';
    final entry = (_log([e])['entries'] as List).single as Map<String, dynamic>;
    expect(entry['startedDateTime'], '2026-01-02T03:04:05.000Z');
    expect(entry['time'], 1000);
    expect(entry['cache'], isEmpty);
    expect(entry['timings'], {'send': 0, 'wait': 1000, 'receive': 0});
    final request = entry['request'] as Map<String, dynamic>;
    expect(request.keys, containsAll(['method', 'url', 'httpVersion', 'cookies', 'headersSize']));
    expect(request['queryString'], hasLength(3));
    expect(request['postData'], {'mimeType': 'application/json', 'text': '{"a":1}'});
    final response = entry['response'] as Map<String, dynamic>;
    expect(response['status'], 201);
    expect(response['content'], {'size': 7, 'mimeType': 'application/json', 'text': '{"b":2}'});
    expect(response['redirectURL'], '');
  });

  test('a form has its fields, and a body that was not kept only a comment', () {
    LogSpyNetworkEntry entry(String type, String body) => LogSpyNetworkEntry(
          id: '1',
          method: 'POST',
          url: Uri.parse('https://a.test/i'),
          startTime: DateTime(2026),
          source: 'dio',
          requestHeaders: [MapEntry('content-type', type)],
          requestBody: body,
        );
    final form = entry('multipart/form-data', 'lines')
      ..requestForm = const [
        LogSpyFormField('user', 'Sara'),
        LogSpyFormField.file('avatar', 'me.png', 3),
      ];
    final entries = _log([form, entry('application/zip', '(binary, 3 B)')])['entries'] as List;
    expect([
      for (final e in entries) ((e as Map)['request'] as Map)['postData']
    ], [
      {
        'mimeType': 'multipart/form-data',
        'params': [
          {'name': 'user', 'value': 'Sara'},
          {'name': 'avatar', 'fileName': 'me.png', 'comment': '3 bytes'},
        ],
      },
      {'mimeType': 'application/zip', 'text': '', 'comment': 'Not captured: (binary, 3 B)'},
    ]);
  });

  test('images are base64, and WebSocket messages are listed as Chrome does', () {
    final image = LogSpyNetworkEntry(
      id: '1',
      method: 'GET',
      url: Uri.parse('https://a.test/i'),
      startTime: DateTime(2026),
      source: 'io',
    )..responseBody = 'data:image/png;base64,AAAA';
    final socket = LogSpyWebSocketEntry(
      id: '2',
      url: Uri.parse('wss://a.test/s'),
      startTime: DateTime(2026),
    )
      ..status = 200
      ..addMessage(LogSpyWebSocketMessage(
          seq: 1, sent: false, data: 'hi', time: DateTime.fromMillisecondsSinceEpoch(1500)));
    final entries = (_log([image, socket])['entries'] as List).cast<Map<String, dynamic>>();
    final content = (entries[0]['response'] as Map)['content'] as Map;
    expect(content['encoding'], 'base64');
    expect(content['text'], 'AAAA');
    expect(entries[1]['_resourceType'], 'websocket');
    expect(entries[1]['_webSocketMessages'], [
      {'type': 'receive', 'time': 1.5, 'opcode': 1, 'data': 'hi'},
    ]);
    expect((entries[1]['response'] as Map)['status'], 101);
  });
}
