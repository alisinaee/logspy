// GENERATED CODE. DO NOT EDIT BY HAND.
// Copied by tool/gen_settings.dart from packages/logspy/lib/src/rules/body_read.dart.
// Formatted here at 80 columns.
// ignore_for_file: curly_braces_in_flow_control_structures

/// How a body is cut and its secrets hidden. Pure Dart, so the server's Lab
/// runs the same rules.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'atoms.dart';
import 'body_limit.dart';
import 'scrubber.dart';
import 'text.dart';

/// A body as it is recorded: its [text], how it was [cut], and whether the
/// text is a note because the body was [over] the limit.
typedef LogSpyReadBody = ({String? text, LogSpyCut? cut, bool over});

String? _safeBody(
  LogSpyScrubber rules,
  String? text,
  Uri url,
  String? contentType,
) {
  final safe = rules.body(text, url: url, contentType: contentType);
  return safe == null ? null : wellFormed(safe);
}

/// Cuts [body] to the [limit] and hides its secrets, in this order: at most
/// the limit is taken, secrets are hidden, then it is cut to the preview.
/// [total] is the size of the whole, when [body] is only its start, and
/// [incomplete] says that the rest never arrived.
LogSpyReadBody readBody(
  Object? body, {
  required LogSpyScrubber rules,
  required Uri url,
  required LogSpyBodyLimit limit,
  String? contentType,
  int? total,
  bool incomplete = false,
}) {
  if (body == null) return (text: null, cut: null, over: false);
  final type = (contentType ?? '').toLowerCase();
  final max = limit.max;
  var kind = 'text';
  var over = false;
  int? size = total;
  String text;

  LogSpyReadBody note(String value) => (text: value, cut: null, over: true);

  if (body is List<int> || body is LogSpyPartialBody) {
    final List<int> bytes;
    if (body is LogSpyPartialBody) {
      bytes = body.head;
      size = body.total;
      over = true;
    } else {
      bytes = body as List<int>;
      size = bytes.length;
      over = bytes.length > max;
    }
    final sizeNote = _size(size ?? bytes.length);
    if (type.startsWith('image/')) {
      if (over || bytes.length > math.min(max, 512 * 1024))
        return note('(image, $sizeNote)');
      return (
        text: describeByteBody(bytes, contentType: contentType, max: max),
        cut: null,
        over: false,
      );
    }
    final textual =
        type.isEmpty ||
        type.contains('json') ||
        type.contains('text') ||
        type.contains('xml') ||
        type.contains('javascript') ||
        type.contains('urlencoded');
    if (!textual) {
      return (text: '(binary, $sizeNote)', cut: null, over: over);
    }
    if (over || incomplete) {
      final head = wholeUtf8(
        bytes.length > max ? bytes.sublist(0, max) : bytes,
      );
      try {
        text = utf8.decode(head);
      } catch (_) {
        if (type.isEmpty)
          return (text: '(binary, $sizeNote)', cut: null, over: over);
        text = utf8.decode(head, allowMalformed: true);
      }
    } else {
      text = describeByteBody(bytes, contentType: contentType, max: max);
    }
  } else if (body is Map || body is List) {
    try {
      // Closed by encodeJson.
      // ignore: close_sinks
      final json = encodeJson(body, max);
      over = json.isCut;
      size = json.total;
      kind = 'json';
      text = utf8.decode(
        over ? wholeUtf8(json.bytes) : json.bytes,
        allowMalformed: true,
      );
    } catch (_) {
      text = utf8Prefix(safeToString(body), max);
    }
  } else {
    final whole =
        body is String
            ? body
            : body is Stream
            ? '(stream)'
            : safeToString(body);
    final length = utf8Length(whole);
    over = length > max || (size != null && size > length);
    size ??= length;
    if (over && whole.startsWith('data:'))
      return note('(binary, ${_size(size)})');
    text = over ? utf8Prefix(whole, max) : whole;
  }

  LogSpyReadBody nothingKept() => note(
    size == null
        ? '(body over the ${max ~/ 1024} KB limit)'
        : '($kind, ${_size(size)}, over the limit)',
  );
  if (over && limit.preview == 0) return nothingKept();
  if (over || incomplete) text = dropLastRun(text);
  final safe = _safeBody(rules, text, url, contentType) ?? '';
  if (!over) return (text: safe, cut: null, over: false);
  final kept = utf8Prefix(safe, limit.preview);
  // Not one whole word of it fits, for example a long run of base64.
  if (kept.isEmpty) return nothingKept();
  return (text: kept, cut: LogSpyCut(utf8Length(kept), size), over: true);
}

/// Text for a request or response body.
String? describeBodyValue(
  Object? body, {
  String? contentType,
  required int max,
}) {
  if (body == null) return null;
  if (body is String) {
    return body.length > max
        ? '(text, ${body.length} chars, over the limit)'
        : body;
  }
  if (body is List<int>)
    return describeByteBody(body, contentType: contentType, max: max);
  if (body is Map || body is List) {
    try {
      // Kept as JSON so its secret fields can still be found.
      final json = jsonEncode(body, toEncodable: (v) => '$v');
      return json.length > max
          ? '(json, ${json.length} chars, over the limit)'
          : json;
    } catch (_) {
      return safeToString(body);
    }
  }
  if (body is Stream) return '(stream)';
  return safeToString(body);
}

/// Text for a byte body: decoded text, a data URL for small images, or a
/// size note.
String describeByteBody(
  List<int> bytes, {
  String? contentType,
  required int max,
}) {
  final type = (contentType ?? '').toLowerCase();
  final size = _size(bytes.length);
  if (type.startsWith('image/')) {
    if (bytes.length > math.min(max, 512 * 1024)) return '(image, $size)';
    final mime = type.split(';').first.trim();
    return 'data:$mime;base64,${base64Encode(bytes)}';
  }
  final textual =
      type.isEmpty ||
      type.contains('json') ||
      type.contains('text') ||
      type.contains('xml') ||
      type.contains('javascript') ||
      type.contains('urlencoded');
  if (textual) {
    if (bytes.length > max) return '(text, $size, over the limit)';
    try {
      return utf8.decode(bytes);
    } catch (_) {
      if (type.isNotEmpty) return utf8.decode(bytes, allowMalformed: true);
    }
  }
  return '(binary, $size)';
}

String _size(int bytes) =>
    bytes < 1024
        ? '$bytes B'
        : bytes < 1024 * 1024
        ? '${(bytes / 1024).toStringAsFixed(1)} KB'
        : '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
