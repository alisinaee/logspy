final RegExp _ansi = RegExp(r'\x1b\[[0-9;]*[a-zA-Z]');
final RegExp _boxChars = RegExp('[┌┐└┘│├┤┬┴┼─┄┈═║╔╗╚╝╟╢]');
final RegExp _boxOnly = RegExp(r'^[┌┐└┘│├┤┬┴┼─┄┈═║╔╗╚╝╟╢\s_\-]+$');

/// Removes terminal colour codes, which Talker and `logger` print.
String stripAnsi(String value) => value.replaceAll(_ansi, '');

/// Whether [line] is only a box border, such as `└──────`.
bool isBoxSeparator(String line) {
  final stripped = stripAnsi(line).trim();
  if (stripped.isEmpty) return false;
  return _boxOnly.hasMatch(stripped) && _boxChars.hasMatch(stripped);
}

/// Removes the `│` border around a boxed log line.
String stripBoxBorder(String line) =>
    stripAnsi(line).replaceFirst(RegExp(r'^[ \t]*│ ?'), '').replaceFirst(RegExp(r' ?│[ \t]*$'), '');

/// Cleans a printed block for display: drops colour codes, box borders and
/// separator lines, and trims blank edges.
String cleanPrinted(String text) {
  if (!text.contains('\x1b') && !_boxChars.hasMatch(text)) return text;
  final lines =
      text.split('\n').where((line) => !isBoxSeparator(line)).map(stripBoxBorder).toList();
  while (lines.isNotEmpty && lines.first.trim().isEmpty) {
    lines.removeAt(0);
  }
  while (lines.isNotEmpty && lines.last.trim().isEmpty) {
    lines.removeLast();
  }
  return lines.join('\n');
}
