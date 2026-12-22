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

/// Failed means finished with status 0 (network error) or >= 400.
bool isFailed(Map<String, Object?> r) {
  if (!isFinished(r)) return false;
  final s = toInt(r['status']);
  return s == null || s == 0 || s >= 400;
}

String statusLabel(Map<String, Object?> r) {
  final s = toInt(r['status']);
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
  return '${formatTime(r['startTime'])} ${r['method'] ?? '?'} '
      '${statusLabel(r)} ${durationLabel(r)} ${r['url'] ?? ''}$fail '
      '(id: ${r['id']})';
}

String shellQuote(String s) => "'${s.replaceAll("'", "'\\''")}'";

/// A cURL command that repeats the request. A body over [maxBodyBytes] is left
/// out, with a comment line saying so: a cut body must not be sent.
String curlFor(Map<String, Object?> r) {
  final buf = StringBuffer(
    'curl -X ${r['method'] ?? 'GET'} '
    '${shellQuote('${r['url'] ?? ''}')}',
  );
  for (final h in headerEntries(r['requestHeader'])) {
    buf.write(' -H ${shellQuote('${h.key}: ${h.value}')}');
  }
  final body = bodyText(r['postData'] ?? r['requestPayload']);
  final size = utf8.encode(body).length;
  if (size > maxBodyBytes) {
    return '# Request body ($size bytes) left out: over the '
        '${maxBodyBytes ~/ 1024} KB limit.\n$buf';
  }
  if (body.isNotEmpty) buf.write(' --data-raw ${shellQuote(body)}');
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
        ..writeln('${r['method'] ?? '?'} ${r['url'] ?? ''}')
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
    b
      ..writeln('\n--- Request body')
      ..writeln(truncateBody(reqBody));
  }
  b.writeln('\n--- Response headers');
  final rs = headerEntries(r['responseHeader']);
  if (rs.isEmpty) b.writeln('(none)');
  for (final h in rs) {
    b.writeln('${h.key}: ${h.value}');
  }
  final resBody = bodyText(r['response']);
  b
    ..writeln('\n--- Response body')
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
