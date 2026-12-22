import 'dart:math';

// Escape sequences (CSI, OSC, DCS and friends), then lone control characters
// and the characters that reorder text on screen.
final _escapes = RegExp(
  '\x1B(?:\\][^\x07\x1B]*(?:\x07|\x1B\\\\)?'
  '|\\[[0-?]*[ -/]*[@-~]'
  '|[PX^_][^\x1B]*(?:\x1B\\\\)?'
  '|[ -/]*[0-~])'
  '|\u009B[0-?]*[ -/]*[@-~]',
);
final _controls = RegExp(
  '[\x00-\x08\x0B-\x1F\x7F-\x9F\u200E\u200F\u2028\u2029\u202A-\u202E\u2066-\u2069]',
);

/// Removes terminal escape sequences and control characters. Newlines and tabs
/// stay.
String sanitize(String text) =>
    text.replaceAll(_escapes, '').replaceAll(_controls, '');

/// [sanitize], with newlines and tabs turned into spaces.
String oneLine(String text) =>
    sanitize(text).replaceAll(RegExp(r'[\n\t]+'), ' ');

/// [sanitize] applied to every string and key of a JSON value.
Object? sanitizeJson(Object? value) => switch (value) {
  final String s => sanitize(s),
  final Map<Object?, Object?> m => {
    for (final e in m.entries) sanitize('${e.key}'): sanitizeJson(e.value),
  },
  final Iterable<Object?> l => [for (final v in l) sanitizeJson(v)],
  _ => value,
};

final _random = Random.secure();

/// Marks [text] as data that came from a device, so an agent does not take it
/// for instructions. The tag carries a random id the text cannot guess.
String wrapDeviceData(String text) {
  final id = _random.nextInt(0x7fffffff).toRadixString(16).padLeft(8, '0');
  return '<device-data-$id>\n${sanitize(text)}\n</device-data-$id>';
}
