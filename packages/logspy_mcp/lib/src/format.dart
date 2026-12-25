import 'dart:convert';

/// Marker the LOGSPY SDK puts at the start of a navigation console line.
const routeMarker = '[ROUTE]\u001f';

/// Max body size shown by `get_request`.
const maxBodyBytes = 20 * 1024;

/// Console line cap for `read_console`.
const maxConsoleLine = 4000;

/// Formats epoch milliseconds as ISO-8601 UTC with millisecond precision.
String formatTime(Object? ms) {
  final value = toInt(ms);
  if (value == null || value <= 0) return '-';
  return DateTime.fromMillisecondsSinceEpoch(
    value,
    isUtc: true,
  ).toIso8601String();
}

int? toInt(Object? v) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v) ?? double.tryParse(v)?.toInt();
  return null;
}

/// Cuts [text] after [max] characters and says how many were left out.
String truncate(String text, int max) {
  if (text.length <= max) return text;
  return '${text.substring(0, max)}... [truncated ${text.length - max} chars]';
}

/// Renders one console atom to text.
String renderAtom(Object? atom) {
  if (atom is! Map) return atom == null ? 'null' : atom.toString();
  final type = atom['type'];
  final value = atom['value'];
  switch (type) {
    case 'string':
    case 'number':
    case 'boolean':
      return '$value';
    case 'null':
      return 'null';
    case 'error':
      if (value is Map) {
        final name = value['name'] ?? 'Error';
        final message = value['message'] ?? '';
        final stack = value['stack'];
        final head = '$name: $message';
        return stack is String && stack.isNotEmpty && !stack.startsWith(head)
            ? '$head\n$stack'
            : (stack is String && stack.isNotEmpty ? stack : head);
      }
      return '$value';
    default:
      if (value is String) return value;
      if (value == null) return type == null ? 'null' : '[$type]';
      return jsonEncode(value);
  }
}

/// Text of a whole console item (`logs` atoms joined by spaces).
String consoleText(Map<String, Object?> item) {
  final logs = item['logs'];
  if (logs is List) return logs.map(renderAtom).join(' ');
  return '';
}

/// A parsed route marker line.
class RouteStep {
  RouteStep({
    required this.operation,
    required this.kind,
    required this.name,
    required this.address,
    required this.jsonUrl,
    required this.timeMs,
  });

  final String operation;
  final String kind;
  final String name;
  final String address;
  final String jsonUrl;
  final int? timeMs;

  /// Returns null when [text] is not a route marker.
  static RouteStep? parse(String text) {
    if (!text.startsWith(routeMarker)) return null;
    final f = text.split('\u001f');
    String at(int i) => i < f.length ? f[i] : '';
    return RouteStep(
      operation: at(1),
      kind: at(2),
      name: at(3),
      address: at(4),
      jsonUrl: at(5),
      timeMs: int.tryParse(at(6)),
    );
  }
}

/// `{method, url}` request headers come as `[[name, value]]` or as a map.
List<MapEntry<String, String>> headerEntries(Object? headers) {
  if (headers is Map) {
    return [
      for (final e in headers.entries) MapEntry('${e.key}', '${e.value}'),
    ];
  }
  if (headers is List) {
    final out = <MapEntry<String, String>>[];
    for (final h in headers) {
      if (h is List && h.isNotEmpty) {
        out.add(MapEntry('${h[0]}', h.length > 1 ? '${h[1]}' : ''));
      } else if (h is Map) {
        out.add(MapEntry('${h['name'] ?? h['key']}', '${h['value']}'));
      }
    }
    return out;
  }
  return const [];
}

/// Body to text: strings as-is, structures as JSON.
String bodyText(Object? body) {
  if (body == null) return '';
  if (body is String) return body;
  try {
    return jsonEncode(body);
  } catch (_) {
    return '$body';
  }
}

/// True once the request has its answer, or failed.
bool isFinished(Map<String, Object?> r) => toInt(r['readyState']) == 4;

/// A WebSocket is a row of its own kind. Its status is 101 or 200 while it is
/// open, 400 after an error, and at the end the code it was closed with.
bool _isWebSocket(Map<String, Object?> r) => r['requestType'] == 'websocket';

/// Failed means finished with status 0 (network error) or >= 400. For a
/// WebSocket it is an error, or anything but a normal close: 1000, 1001 or no
/// code.
bool isFailed(Map<String, Object?> r) {
  if (!isFinished(r)) return false;
  final s = toInt(r['status']);
  if (_isWebSocket(r)) {
    return s != null && s >= 400 && !const {1000, 1001, 1005}.contains(s);
  }
  return s == null || s == 0 || s >= 400;
}

/// The method of a request, or `WS` for a WebSocket.
String methodLabel(Map<String, Object?> r) =>
    _isWebSocket(r) ? 'WS' : '${r['method'] ?? '?'}';

/// The status in short: `200`, `pending`, `ERR` without an answer, and `open`
/// or `closed 4000` for a WebSocket.
String statusLabel(Map<String, Object?> r) {
  final s = toInt(r['status']);
  if (_isWebSocket(r)) {
    if (s == null || s == 0) return 'pending';
    if (s < 400) return 'open';
    return s < 1000 ? 'ERR' : 'closed $s';
  }
  if (!isFinished(r)) return s == null || s == 0 ? 'pending' : '$s...';
  if (s == null || s == 0) return 'ERR';
  return '$s';
}

String durationLabel(Map<String, Object?> r) {
  var cost = toInt(r['costTime']);
  final start = toInt(r['startTime']);
  final end = toInt(r['endTime']);
  if ((cost == null || cost <= 0) && start != null && end != null) {
    cost = end - start;
  }
  if (!isFinished(r) || cost == null || cost < 0) return '-';
  return '${cost}ms';
}

/// One summary line for a request, with its id for `get_request`.
String networkLine(Map<String, Object?> r) {
  final fail = isFailed(r) ? ' FAILED' : '';
  return '${formatTime(r['startTime'])} ${methodLabel(r)} '
      '${statusLabel(r)} ${durationLabel(r)} ${r['url'] ?? ''}$fail '
      '(id: ${r['id']})';
}

String shellQuote(String s) => "'${s.replaceAll("'", "'\\''")}'";

final _httpMethodToken = RegExp(r'^[A-Za-z0-9_-]+$');

String _safeMethod(String method) =>
    _httpMethodToken.hasMatch(method) ? method : shellQuote(method);

String _safeFormFileName(String raw) {
  final cleaned = raw.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '').trim();
  if (cleaned.isEmpty ||
      cleaned.contains('/') ||
      cleaned.contains(r'\') ||
      cleaned.contains(';') ||
      cleaned == '.' ||
      cleaned == '..' ||
      cleaned.startsWith('~') ||
      cleaned.startsWith('-') ||
      cleaned.startsWith('@') ||
      cleaned.startsWith('<')) {
    return '';
  }
  return cleaned;
}

/// The `--form` value that sends a file, or null when it cannot be sent safely.
/// curl ends the name at the first `=`, and reads a comma outside of quotes as
/// the start of another file.
String? _formFileValue(String name, String rawFileName) {
  final file = _safeFormFileName(rawFileName);
  if (file.isEmpty || name.contains('=')) return null;
  final quoted = file.contains(',') || file.contains('"');
  return quoted ? '$name=@"${file.replaceAll('"', r'\"')}"' : '$name=@$file';
}

// What a device writes in place of a request body it did not keep.
final _bodyNote = RegExp(
  r'^\((?:stream|(?:binary|image), [\d.]+ [KM]?B|(?:text|json), [\d.]+ \w+, over the limit'
  r'|body over the \d+ KB limit)\)$',
);

// A file in the fields of a form, such as `(file name="me.png" size=3)`.
final _formFile = RegExp(r'^\(file\b(?:.*?\bname="([^"]*)")?.*\)$');

/// `First 204800 of 8812345 bytes` when the device kept only the start of a
/// body, else null. [cut] is `requestTruncated` or `responseTruncated`.
String? cutLabel(Object? cut) {
  if (cut is! Map) return null;
  final total = cut['total'];
  return 'First ${cut['kept']} ${total == null ? '' : 'of $total '}bytes';
}

/// A cURL command that repeats the request. What the device did not keep, and a
/// body over [maxBodyBytes], is left out with a comment line saying so: neither
/// a note nor a cut body must be sent.
String curlFor(Map<String, Object?> r) {
  final method = '${r['method'] ?? 'GET'}'.toUpperCase();
  final headers = headerEntries(r['requestHeader']);
  final contentType =
      headers
          .where((h) => h.key.toLowerCase() == 'content-type')
          .map((h) => h.value.toLowerCase())
          .firstOrNull ??
      '';
  final payload = r['requestPayload'];
  final form =
      payload is List && contentType.startsWith('multipart/')
          ? payload.whereType<List<Object?>>().where((f) => f.length == 2)
          : null;
  // With `-X HEAD`, curl waits for a body that never comes.
  final head = method == 'HEAD';
  final buf = StringBuffer(
    'curl ${head ? '--head' : '-X ${_safeMethod(method)}'} '
    '${shellQuote('${r['url'] ?? ''}')}',
  );
  for (final h in headers) {
    // curl adds it for a form, with the boundary it uses.
    if (form != null && h.key.toLowerCase() == 'content-type') continue;
    buf.write(' -H ${shellQuote('${h.key}: ${h.value}')}');
  }
  final body = bodyText(r['postData'] ?? payload);
  final cut = cutLabel(r['requestTruncated']);
  if (cut != null) {
    return '# body incomplete: the device kept only the $cut of the request body.\n$buf';
  }
  if (body.isEmpty) return buf.toString();
  if (head) {
    return '# Request body left out: curl sends none with --head.\n$buf';
  }
  final size = utf8.encode(body).length;
  if (size > maxBodyBytes) {
    return '# Request body ($size bytes) left out: over the '
        '${maxBodyBytes ~/ 1024} KB limit.\n$buf';
  }
  if (form != null) {
    final lost = <String>[];
    for (final [name, value] in form) {
      final file = _formFile.firstMatch('$value');
      if (file == null) {
        buf.write(' --form-string ${shellQuote('$name=$value')}');
      } else {
        final value = _formFileValue('$name', file[1] ?? '');
        if (value == null) {
          lost.add('$name'.replaceAll(RegExp(r'[\r\n]+'), ' '));
        } else {
          buf.write(' --form ${shellQuote(value)}');
        }
      }
    }
    return lost.isEmpty
        ? '$buf'
        : '# File not captured: ${lost.join(', ')}.\n$buf';
  }
  if (_bodyNote.hasMatch(body)) {
    return '# Request body not captured: $body.\n$buf';
  }
  if (contentType.startsWith('image/') && body.startsWith('data:image/')) {
    return '# Request body not captured: ${body.split(';').first.substring(5)}.\n$buf';
  }
  buf.write(' --data-raw ${shellQuote(body)}');
  return buf.toString();
}

/// Truncates a body to [maxBodyBytes] bytes of UTF-8 text.
String truncateBody(String body) {
  final bytes = utf8.encode(body);
  if (bytes.length <= maxBodyBytes) return body;
  final cut = utf8.decode(bytes.sublist(0, maxBodyBytes), allowMalformed: true);
  return '$cut\n... [truncated, ${bytes.length} bytes total]';
}

/// Full request and response text.
String describeRequest(Map<String, Object?> r) {
  final b =
      StringBuffer()
        ..writeln('${methodLabel(r)} ${r['url'] ?? ''}')
        ..writeln('id: ${r['id']}')
        ..writeln('type: ${r['requestType'] ?? '-'}')
        ..writeln(
          'status: ${statusLabel(r)} ${r['statusText'] ?? ''}'.trimRight(),
        )
        ..writeln('started: ${formatTime(r['startTime'])}')
        ..writeln('duration: ${durationLabel(r)}');
  if ((r['responseReason'] ?? '') != '') {
    b.writeln('reason: ${r['responseReason']}');
  }
  b.writeln('\n--- Request headers');
  final rq = headerEntries(r['requestHeader']);
  if (rq.isEmpty) b.writeln('(none)');
  for (final h in rq) {
    b.writeln('${h.key}: ${h.value}');
  }
  final reqBody = bodyText(r['postData'] ?? r['requestPayload']);
  if (reqBody.isNotEmpty) {
    final cut = cutLabel(r['requestTruncated']);
    b
      ..writeln('\n--- Request body${cut == null ? '' : ' (cut: $cut)'}')
      ..writeln(truncateBody(reqBody));
  }
  b.writeln('\n--- Response headers');
  final rs = headerEntries(r['responseHeader']);
  if (rs.isEmpty) b.writeln('(none)');
  for (final h in rs) {
    b.writeln('${h.key}: ${h.value}');
  }
  final resBody = bodyText(r['response']);
  final cut = cutLabel(r['responseTruncated']);
  b
    ..writeln('\n--- Response body${cut == null ? '' : ' (cut: $cut)'}')
    ..writeln(resBody.isEmpty ? '(empty)' : truncateBody(resBody))
    ..writeln('\n--- cURL')
    ..writeln(curlFor(r));
  return b.toString().trimRight();
}

/// Flattens a nested map to `a.b: value` lines.
List<String> flatten(Object? value, [String prefix = '']) {
  final out = <String>[];
  if (value is Map) {
    for (final e in value.entries) {
      if (e.key == 'id' && prefix.isEmpty) continue;
      out.addAll(
        flatten(e.value, prefix.isEmpty ? '${e.key}' : '$prefix.${e.key}'),
      );
    }
  } else {
    final text = value is List ? jsonEncode(value) : '$value';
    out.add('$prefix: ${truncate(text, 500)}');
  }
  return out;
}
