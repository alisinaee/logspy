import '../model/entries.dart';
import '../model/websocket_entry.dart';

/// Quotes [value] for a POSIX shell.
String shellQuote(String value) => "'${value.replaceAll("'", r"'\''")}'";

const Set<String> _skipHeaders = {'content-length', 'host', 'connection'};

/// A cURL command that repeats [request]. Redacted headers stay redacted.
String buildCurl(LogSpyNetworkEntry request) {
  final lines = ['curl -X ${request.method} ${shellQuote(request.url.toString())}'];
  for (final h in request.requestHeaders) {
    if (_skipHeaders.contains(h.key.toLowerCase())) continue;
    lines.add('  -H ${shellQuote('${h.key}: ${h.value}')}');
  }
  final body = request.requestBody;
  final notes = <String>[];
  if (body != null && body.isNotEmpty) {
    if (body.startsWith('(binary') || body.startsWith('(stream')) {
      notes.add('body not captured: $body');
    } else {
      lines.add('  --data-raw ${shellQuote(body)}');
    }
  }
  final command = lines.join(' \\\n');
  return notes.isEmpty ? command : '$command\n# ${notes.join('; ')}';
}

/// The request and response as readable text, for "Copy request and
/// response".
String describeRequest(LogSpyNetworkEntry r) {
  final out = StringBuffer()
    ..writeln('${r.method} ${r.url}')
    ..writeln('Status: ${r.status} ${r.statusText}'.trimRight());
  final d = r.duration;
  if (d != null) out.writeln('Time: ${d.inMilliseconds} ms');
  if (r.requestHeaders.isNotEmpty) {
    out.writeln('\nRequest headers:');
    for (final h in r.requestHeaders) {
      out.writeln('  ${h.key}: ${h.value}');
    }
  }
  if ((r.requestBody ?? '').isNotEmpty) out.writeln('\nRequest body:\n${r.requestBody}');
  if (r.responseHeaders.isNotEmpty) {
    out.writeln('\nResponse headers:');
    for (final h in r.responseHeaders) {
      out.writeln('  ${h.key}: ${h.value}');
    }
  }
  if (r.error != null) out.writeln('\nError: ${r.error}');
  final body = r.responseBody;
  if (body != null && body.isNotEmpty && !body.startsWith('data:')) {
    out.writeln('\nResponse body:\n$body');
    if (r.error == null && r.responseReason != null) out.writeln('\n(${r.responseReason})');
  } else if (r.responseReason != null) {
    out.writeln('\nResponse body: ${r.responseReason}');
  }
  if (r is LogSpyWebSocketEntry && r.messages.isNotEmpty) {
    out.writeln('\nMessages:');
    for (final m in r.messages) {
      out.writeln('  ${m.sent ? '>' : '<'} ${m.data}');
    }
  }
  return out.toString().trimRight();
}
