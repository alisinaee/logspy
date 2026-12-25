import '../model/entries.dart';
import '../model/websocket_entry.dart';
import 'body_note.dart';

/// Quotes [value] for a POSIX shell.
String shellQuote(String value) => "'${value.replaceAll("'", r"'\''")}'";

const Set<String> _skipHeaders = {'content-length', 'host', 'connection'};

final RegExp _httpMethodToken = RegExp(r'^[A-Za-z0-9_-]+$');

String _safeMethod(String method) =>
    _httpMethodToken.hasMatch(method) ? method : shellQuote(method);

/// Accepts only a plain filename without path segments or curl form separators
/// so a crafted upload cannot make curl read an arbitrary local file.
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
String? _formFile(String name, String rawFileName) {
  final file = _safeFormFileName(rawFileName);
  if (file.isEmpty || name.contains('=')) return null;
  final quoted = file.contains(',') || file.contains('"');
  return quoted ? '$name=@"${file.replaceAll('"', r'\"')}"' : '$name=@$file';
}

// A line break would end the comment, and the rest would run as a command.
String _oneLine(String text) => text.replaceAll(RegExp(r'[\r\n]+'), ' ');

/// A cURL command that repeats [request]. Redacted headers stay redacted. A
/// comment says what LOGSPY does not have.
String buildCurl(LogSpyNetworkEntry request) {
  final form = request.requestForm;
  final body = request.requestBody ?? '';
  // With `-X HEAD`, curl waits for a body that never comes.
  final head = request.method == 'HEAD';
  final lines = [
    'curl ${head ? '--head' : '-X ${_safeMethod(request.method)}'} '
        '${shellQuote(request.url.toString())}',
  ];
  for (final h in request.requestHeaders) {
    final name = h.key.toLowerCase();
    if (_skipHeaders.contains(name)) continue;
    // curl adds it for a form, with the boundary it uses.
    if (form != null && name == 'content-type') continue;
    lines.add('  -H ${shellQuote('${h.key}: ${h.value}')}');
  }
  final notes = <String>[];
  if (head) {
    if (body.isNotEmpty) notes.add('body left out: curl sends none with --head');
  } else if (request.requestTruncated case final cut?) {
    // Never sent as if it were whole.
    notes.add('body incomplete: ${cut.label}');
  } else if (form != null) {
    for (final field in form) {
      if (field.size == null) {
        lines.add('  --form-string ${shellQuote('${field.name}=${field.value}')}');
      } else {
        final file = _formFile(field.name, field.value);
        if (file == null) {
          notes.add('file not captured: ${_oneLine(field.name)}');
        } else {
          lines.add('  --form ${shellQuote(file)}');
        }
      }
    }
  } else if (requestBodyNote(request) case final note?) {
    notes.add('body not captured: $note');
  } else if (body.isNotEmpty) {
    lines.add('  --data-raw ${shellQuote(body)}');
  }
  final command = lines.join(' \\\n');
  return notes.isEmpty ? command : '$command\n# ${notes.join('; ')}';
}

/// The request and response as readable text, for "Copy request and
/// response".
String describeRequest(LogSpyNetworkEntry r) {
  final out = StringBuffer()
    ..writeln('${r.method} ${r.url}')
    ..writeln('Status: ${r.statusLine}');
  final d = r.duration;
  if (d != null) out.writeln('Time: ${d.inMilliseconds} ms');
  if (r.requestHeaders.isNotEmpty) {
    out.writeln('\nRequest headers:');
    for (final h in r.requestHeaders) {
      out.writeln('  ${h.key}: ${h.value}');
    }
  }
  if ((r.requestBody ?? '').isNotEmpty) out.writeln('\nRequest body:\n${r.requestBody}');
  if (r.requestTruncated case final cut?) out.writeln('\n(Request body: ${cut.label})');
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
  } else if (r.error == null && r.responseReason != null) {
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
