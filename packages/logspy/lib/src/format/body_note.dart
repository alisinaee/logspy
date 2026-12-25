import '../model/entries.dart';

final RegExp _note = RegExp(
  r'^\((?:stream|(?:binary|image), [\d.]+ [KM]?B|(?:text|json), [\d.]+ \w+, over the limit'
  r'|body over the \d+ KB limit)\)$',
);

/// What LOGSPY wrote in place of the body of [request], or null when it has the
/// body itself. A note must not be sent as data.
String? requestBodyNote(LogSpyNetworkEntry request) {
  final body = request.requestBody ?? '';
  if (_note.hasMatch(body)) return body;
  // An image is kept as a data URL. An app can also send one as text.
  final comma = body.startsWith('data:image/') ? body.indexOf(';base64,') : -1;
  if (comma < 0 || !_header(request, 'content-type').startsWith('image/')) return null;
  return '(${body.substring(5, comma)})';
}

String _header(LogSpyNetworkEntry request, String name) {
  for (final h in request.requestHeaders) {
    if (h.key.toLowerCase() == name) return h.value.toLowerCase();
  }
  return '';
}
