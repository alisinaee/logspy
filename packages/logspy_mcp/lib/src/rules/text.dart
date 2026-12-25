// GENERATED CODE. DO NOT EDIT BY HAND.
// Copied by tool/gen_settings.dart from packages/logspy/lib/src/rules/text.dart.
// Formatted here at 80 columns.
// ignore_for_file: curly_braces_in_flow_control_structures

import 'dart:convert';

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
String stripBoxBorder(String line) => stripAnsi(line)
    .replaceFirst(RegExp(r'^[ \t]*│ ?'), '')
    .replaceFirst(RegExp(r' ?│[ \t]*$'), '');

/// Cleans a printed block for display: drops colour codes, box borders and
/// separator lines, and trims blank edges.
String cleanPrinted(String text) {
  if (!text.contains('\x1b') && !_boxChars.hasMatch(text)) return text;
  final lines =
      text
          .split('\n')
          .where((line) => !isBoxSeparator(line))
          .map(stripBoxBorder)
          .toList();
  while (lines.isNotEmpty && lines.first.trim().isEmpty) {
    lines.removeAt(0);
  }
  while (lines.isNotEmpty && lines.last.trim().isEmpty) {
    lines.removeLast();
  }
  return lines.join('\n');
}

/// [text] cut to [max] characters, never through a surrogate pair.
String cutText(String text, int max) {
  if (text.length <= max) return text;
  final last = text.codeUnitAt(max - 1);
  return text.substring(0, last >= 0xD800 && last <= 0xDBFF ? max - 1 : max);
}

/// [text] with `�` for half an emoji, as an app leaves it when it cuts a text
/// in the wrong place. Flutter throws when it has to draw one.
String wellFormed(String text) {
  for (var i = 0; i < text.length; i++) {
    final unit = text.codeUnitAt(i);
    if (unit < 0xD800 || unit > 0xDFFF) continue;
    final paired =
        unit <= 0xDBFF &&
        i + 1 < text.length &&
        text.codeUnitAt(i + 1) & 0xFC00 == 0xDC00;
    if (!paired) return utf8.decode(utf8.encode(text));
    i++;
  }
  return text;
}
