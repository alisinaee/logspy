/// HAR 1.2, the format browser developer tools import and export.
///
/// Entries hold the recorded copies, so what was redacted stays redacted.
library;

import 'dart:convert';

import '../core/version.dart';
import '../model/entries.dart';
import '../model/websocket_entry.dart';
import 'body_note.dart';

/// [entries] as a HAR 1.2 document.
String buildHar(Iterable<LogSpyNetworkEntry> entries) =>
    const JsonEncoder.withIndent('  ').convert({
      'log': {
        'version': '1.2',
        'creator': {'name': 'LOGSPY', 'version': logspyVersion},
        'entries': [for (final e in entries) _entry(e)],
      },
    });

Map<String, Object?> _entry(LogSpyNetworkEntry e) {
  final time = e.duration?.inMilliseconds ?? 0;
  return {
    'startedDateTime': e.startTime.toUtc().toIso8601String(),
    'time': time,
    'request': _request(e),
    'response': _response(e),
    'cache': <String, Object?>{},
    'timings': {'send': 0, 'wait': time, 'receive': 0},
    if (e is LogSpyWebSocketEntry) ...{
      '_resourceType': 'websocket',
      '_webSocketMessages': [
        for (final m in e.messages)
          {
            'type': m.direction,
            'time': m.time.millisecondsSinceEpoch / 1000,
            // The binary content is not kept, so the note travels as text.
            'opcode': 1,
            'data': m.data,
          },
      ],
    },
    if (e.error != null) '_error': e.error,
  };
}

String? _header(List<MapEntry<String, String>> headers, String name) {
  for (final h in headers) {
    if (h.key.toLowerCase() == name) return h.value;
  }
  return null;
}

List<Map<String, String>> _headers(List<MapEntry<String, String>> headers) => [
      for (final h in headers) {'name': h.key, 'value': h.value},
    ];

String _decode(String text) {
  try {
    return Uri.decodeQueryComponent(text);
  } catch (_) {
    return text;
  }
}

List<Map<String, String>> _query(Uri url) => [
      if (url.query.isNotEmpty)
        for (final part in url.query.split('&'))
          if (part.isNotEmpty)
            {
              'name': _decode(part.split('=').first),
              'value': _decode(part.contains('=') ? part.substring(part.indexOf('=') + 1) : ''),
            },
    ];

Map<String, Object?> _request(LogSpyNetworkEntry e) {
  final body = e.requestBody;
  final form = e.requestForm;
  final note = requestBodyNote(e);
  return {
    'method': e.method,
    'url': e.url.toString(),
    'httpVersion': 'HTTP/1.1',
    'cookies': <Object>[],
    'headers': _headers(e.requestHeaders),
    'queryString': _query(e.url),
    if (body != null && body.isNotEmpty)
      'postData': {
        'mimeType': _header(e.requestHeaders, 'content-type') ?? '',
        if (form != null)
          'params': [
            for (final f in form)
              if (f.size == null)
                {'name': f.name, 'value': f.value}
              else
                {'name': f.name, 'fileName': f.value, 'comment': '${f.size} bytes'},
          ]
        else
          'text': note == null ? body : '',
        if (note != null) 'comment': 'Not captured: $note',
        if (e.requestTruncated case final cut?) 'comment': 'Body incomplete: ${cut.label}',
      },
    'headersSize': -1,
    'bodySize': -1,
  };
}

Map<String, Object?> _response(LogSpyNetworkEntry e) {
  var body = e.responseBody ?? '';
  var base64 = false;
  if (body.startsWith('data:')) {
    final comma = body.indexOf(';base64,');
    if (comma > 0) {
      body = body.substring(comma + 8);
      base64 = true;
    }
  }
  return {
    'status': e is LogSpyWebSocketEntry && e.status != 0 ? 101 : e.status,
    'statusText': e.statusText,
    'httpVersion': 'HTTP/1.1',
    'cookies': <Object>[],
    'headers': _headers(e.responseHeaders),
    'content': {
      'size': e.responseTruncated?.total ?? body.length,
      'mimeType': e.contentType ?? '',
      if (body.isNotEmpty) 'text': body,
      if (base64) 'encoding': 'base64',
      if (e.responseReason != null) 'comment': e.responseReason,
    },
    'redirectURL': _header(e.responseHeaders, 'location') ?? '',
    'headersSize': -1,
    'bodySize': -1,
  };
}
