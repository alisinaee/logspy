// GENERATED CODE. DO NOT EDIT BY HAND.
// Copied by tool/gen_settings.dart from packages/logspy/lib/src/rules/socket_text.dart.
// Formatted here at 80 columns.
// ignore_for_file: curly_braces_in_flow_control_structures

/// How one WebSocket message is recorded. Pure Dart, so the server's Lab runs
/// the same rules.
library;

import 'atoms.dart';
import 'body_limit.dart';
import 'scrubber.dart';
import 'text.dart';

/// Longest recorded text message.
const int socketMaxTextLength = 20000;

/// Most messages recorded in one second, for one socket.
const int socketMaxMessagesPerSecond = 50;

/// What is recorded of the message [data] of the socket at [address], which is
/// [url] with its secrets hidden.
String socketMessageText(
  Object? data, {
  required LogSpyScrubber rules,
  required String address,
  required Uri url,
}) {
  if (data is List<int>) return '[binary ${data.length} bytes]';
  final text = data is String ? data : safeToString(data);
  final limit = LogSpyBodyLimit(rules.capture, address);
  final over = utf8Length(text) > limit.max;
  if (over && limit.preview == 0)
    return '(text, ${text.length} chars, over the limit)';
  var safe =
      rules.body(
        over ? dropLastRun(utf8Prefix(text, limit.max)) : text,
        url: url,
      )!;
  if (over) safe = utf8Prefix(safe, limit.preview);
  const max = socketMaxTextLength;
  final long = safe.length > max;
  if (long) safe = cutText(safe, max);
  return wellFormed(over || long ? '$safe… (cut)' : safe);
}
