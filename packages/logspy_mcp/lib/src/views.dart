import 'format.dart';

/// A console line as people read it: route markers become `[route] ...`.
String consoleDisplay(Map<String, Object?> item) {
  final text = consoleText(item);
  final step = RouteStep.parse(text);
  if (step == null) return text;
  return '[route] ${step.operation} ${step.kind} "${step.name}" '
      '${step.address}';
}

String? _iso(Object? ms) {
  final text = formatTime(ms);
  return text == '-' ? null : text;
}

/// Stable JSON form of a console line.
Map<String, Object?> consoleJson(Map<String, Object?> item) => {
  'id': item['id'],
  'time': _iso(item['time']),
  'level': '${item['logType'] ?? 'log'}',
  'text': consoleDisplay(item),
  'route': item['url'],
};

/// Navigation steps among console lines, oldest first.
List<Map<String, Object?>> routeSteps(Iterable<Map<String, Object?>> console) =>
    [
      for (final item in console)
        if (RouteStep.parse(consoleText(item)) case final step?)
          {
            'time': _iso(step.timeMs ?? item['time']),
            'operation': step.operation,
            'kind': step.kind,
            'name': step.name,
            'address': step.address,
            'jsonUrl': step.jsonUrl.isEmpty ? null : step.jsonUrl,
          },
    ];

int? _duration(Map<String, Object?> r) =>
    int.tryParse(durationLabel(r).replaceAll('ms', ''));

/// Stable JSON summary of a request.
Map<String, Object?> requestJson(Map<String, Object?> r) => {
  'id': '${r['id']}',
  'time': _iso(r['startTime']),
  'type': r['requestType'],
  'method': '${r['method'] ?? '?'}',
  'url': '${r['url'] ?? ''}',
  'status': toInt(r['status']),
  'durationMs': _duration(r),
  'pending': !isFinished(r),
  'failed': isFailed(r),
};

/// Stable JSON form of one request with headers, bodies and cURL.
Map<String, Object?> requestDetailJson(Map<String, Object?> r) {
  List<List<String>> headers(Object? h) => [
    for (final e in headerEntries(h)) [e.key, e.value],
  ];
  return {
    ...requestJson(r),
    'statusText': r['statusText'],
    'reason': r['responseReason'],
    'requestHeaders': headers(r['requestHeader']),
    'requestBody': truncateBody(bodyText(r['postData'] ?? r['requestPayload'])),
    'responseHeaders': headers(r['responseHeader']),
    'responseBody': truncateBody(bodyText(r['response'])),
    if (r['requestTruncated'] != null)
      'requestTruncated': r['requestTruncated'],
    if (r['responseTruncated'] != null)
      'responseTruncated': r['responseTruncated'],
    'curl': curlFor(r),
  };
}
