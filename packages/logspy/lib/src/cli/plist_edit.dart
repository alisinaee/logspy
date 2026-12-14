/// Careful string edits for Apple property list files (Info.plist and
/// entitlements). Pure Dart: no XML package, existing text is never rewritten.
library;

/// One `<key>` plus its value inside a plist dict.
class PlistEntry {
  /// Creates an entry.
  const PlistEntry(this.key, this.keyStart, this.valueStart, this.valueEnd);

  /// The key text.
  final String key;

  /// Index of the `<key>` tag.
  final int keyStart;

  /// Index where the value element starts.
  final int valueStart;

  /// Index just after the value element.
  final int valueEnd;
}

/// A parsed `<dict>` (only the positions, not a copy of the text).
class PlistDict {
  /// Creates a dict view.
  const PlistDict(this.openEnd, this.closeStart, this.entries);

  /// Index just after `<dict>`.
  final int openEnd;

  /// Index of `</dict>`.
  final int closeStart;

  /// The entries in file order.
  final List<PlistEntry> entries;

  /// The entry named [key], or null.
  PlistEntry? find(String key) {
    for (final e in entries) {
      if (e.key == key) return e;
    }
    return null;
  }
}

/// Thrown when a plist does not have the shape these edits expect.
class PlistFormatException implements Exception {
  /// Creates the exception.
  const PlistFormatException(this.message);

  /// What is wrong.
  final String message;

  @override
  String toString() => message;
}

final RegExp _tag = RegExp(r'<(!--.*?--|\?.*?\?|/?[A-Za-z]+)([^>]*?)(/?)>', dotAll: true);

class _Tag {
  _Tag(this.name, this.start, this.end, this.selfClosing);
  final String name;
  final int start;
  final int end;
  final bool selfClosing;
  bool get isClose => name.startsWith('/');
}

_Tag? _nextTag(String s, int from) {
  var pos = from;
  while (true) {
    final at = s.indexOf('<', pos);
    if (at < 0) return null;
    if (s.startsWith('<!DOCTYPE', at)) {
      final end = s.indexOf('>', at);
      if (end < 0) return null;
      pos = end + 1;
      continue;
    }
    final m = _tag.matchAsPrefix(s, at);
    if (m == null) {
      pos = at + 1;
      continue;
    }
    final name = m.group(1)!;
    if (name.startsWith('!--') || name.startsWith('?')) {
      pos = m.end;
      continue;
    }
    return _Tag(name, m.start, m.end, m.group(3) == '/');
  }
}

/// Parses the root `<dict>` of [s].
PlistDict parsePlist(String s) {
  var tag = _nextTag(s, 0);
  while (tag != null && tag.name != 'plist') {
    tag = _nextTag(s, tag.end);
  }
  if (tag == null) throw const PlistFormatException('no <plist> element');
  final dictTag = _nextTag(s, tag.end);
  if (dictTag == null || dictTag.name != 'dict' || dictTag.selfClosing) {
    throw const PlistFormatException('root of the plist is not a <dict>');
  }
  return _parseDict(s, dictTag.end);
}

/// Parses the dict that is the value of [entry], or null if it is not a dict.
PlistDict? dictValue(String s, PlistEntry entry) {
  final t = _nextTag(s, entry.valueStart);
  if (t == null || t.start != entry.valueStart) return null;
  if (t.name != 'dict' || t.selfClosing) return null;
  return _parseDict(s, t.end);
}

PlistDict _parseDict(String s, int openEnd) {
  final entries = <PlistEntry>[];
  var pos = openEnd;
  while (true) {
    final t = _nextTag(s, pos);
    if (t == null) throw const PlistFormatException('unterminated <dict>');
    if (t.name == '/dict') return PlistDict(openEnd, t.start, entries);
    if (t.name != 'key' || t.selfClosing) {
      throw PlistFormatException('unexpected <${t.name}> where a key belongs');
    }
    final close = s.indexOf('</key>', t.end);
    if (close < 0) throw const PlistFormatException('unterminated <key>');
    final key = _unescape(s.substring(t.end, close));
    final valueTag = _nextTag(s, close + 6);
    if (valueTag == null) throw const PlistFormatException('key has no value');
    final valueEnd = _skipValue(s, valueTag);
    entries.add(PlistEntry(key, t.start, valueTag.start, valueEnd));
    pos = valueEnd;
  }
}

int _skipValue(String s, _Tag t) {
  if (t.selfClosing) return t.end;
  switch (t.name) {
    case 'dict':
      final d = _parseDict(s, t.end);
      return d.closeStart + '</dict>'.length;
    case 'array':
      var pos = t.end;
      while (true) {
        final n = _nextTag(s, pos);
        if (n == null) throw const PlistFormatException('unterminated <array>');
        if (n.name == '/array') return n.end;
        pos = _skipValue(s, n);
      }
    default:
      final close = s.indexOf('</${t.name}>', t.end);
      if (close < 0) throw PlistFormatException('unterminated <${t.name}>');
      return close + t.name.length + 3;
  }
}

String _unescape(String v) => v
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');

String _lineIndent(String s, int index) {
  final lineStart = s.lastIndexOf('\n', index - 1) + 1;
  final prefix = s.substring(lineStart, index);
  return prefix.trim().isEmpty ? prefix : '';
}

/// Result of [ensurePlistValue].
class PlistEdit {
  /// Creates a result.
  const PlistEdit(this.content, {this.problem});

  /// The (possibly unchanged) file content.
  final String content;

  /// Set when the file could not be edited and why.
  final String? problem;
}

/// Makes sure the dict path [path] ends in a key whose value is [valueXml]
/// (for example `<true/>`). With [replaceExisting] false an existing value of
/// any kind is accepted; with true it is replaced when it differs.
///
/// Missing keys are inserted with the file's own indentation and line endings.
/// Nothing else in the file is touched, so running it twice changes nothing.
PlistEdit ensurePlistValue(
  String content,
  List<String> path,
  String valueXml, {
  bool replaceExisting = true,
}) {
  final nl = content.contains('\r\n') ? '\r\n' : '\n';
  final PlistDict root;
  try {
    root = parsePlist(content);
  } on PlistFormatException catch (e) {
    return PlistEdit(content, problem: e.message);
  }
  final unit = root.entries.isNotEmpty
      ? (_lineIndent(content, root.entries.first.keyStart).isEmpty
          ? '\t'
          : _lineIndent(content, root.entries.first.keyStart))
      : '\t';

  var dict = root;
  for (var i = 0; i < path.length; i++) {
    final entry = dict.find(path[i]);
    final isLeaf = i == path.length - 1;
    if (entry == null) {
      final indent = _childIndent(content, dict, unit);
      final text = _build(path.sublist(i), valueXml, indent, unit, nl);
      return PlistEdit(_insertIntoDict(content, dict, text, nl));
    }
    if (isLeaf) {
      final current = content.substring(entry.valueStart, entry.valueEnd);
      if (!replaceExisting || current == valueXml) return PlistEdit(content);
      return PlistEdit(content.replaceRange(entry.valueStart, entry.valueEnd, valueXml));
    }
    final child = dictValue(content, entry);
    if (child != null) {
      dict = child;
      continue;
    }
    final t = _nextTag(content, entry.valueStart);
    if (t != null && t.name == 'dict' && t.selfClosing) {
      final indent = _lineIndent(content, entry.keyStart);
      final inner = _build(path.sublist(i + 1), valueXml, indent + unit, unit, nl);
      final text = '<dict>$nl$inner$indent</dict>';
      return PlistEdit(content.replaceRange(entry.valueStart, entry.valueEnd, text));
    }
    return PlistEdit(content, problem: '${path[i]} is not a dictionary, edit it by hand');
  }
  return PlistEdit(content);
}

String _childIndent(String s, PlistDict dict, String unit) {
  if (dict.entries.isNotEmpty) {
    return _lineIndent(s, dict.entries.first.keyStart);
  }
  return _lineIndent(s, dict.closeStart) + unit;
}

String _build(List<String> keys, String leafXml, String indent, String unit, String nl) {
  final b = StringBuffer('$indent<key>${_escape(keys.first)}</key>$nl');
  if (keys.length == 1) {
    b.write('$indent$leafXml$nl');
  } else {
    b
      ..write('$indent<dict>$nl')
      ..write(_build(keys.sublist(1), leafXml, indent + unit, unit, nl))
      ..write('$indent</dict>$nl');
  }
  return b.toString();
}

String _escape(String v) =>
    v.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

String _insertIntoDict(String s, PlistDict dict, String text, String nl) {
  final at = dict.closeStart;
  final lineStart = s.lastIndexOf('\n', at - 1) + 1;
  if (s.substring(lineStart, at).trim().isEmpty) {
    return s.replaceRange(lineStart, lineStart, text);
  }
  return s.replaceRange(at, at, '$nl$text');
}

/// Whether [path] already holds a value in [content]. When [valueXml] is
/// given the value must equal it.
bool plistHas(String content, List<String> path, [String? valueXml]) {
  try {
    var dict = parsePlist(content);
    for (var i = 0; i < path.length; i++) {
      final entry = dict.find(path[i]);
      if (entry == null) return false;
      if (i == path.length - 1) {
        return valueXml == null || content.substring(entry.valueStart, entry.valueEnd) == valueXml;
      }
      final child = dictValue(content, entry);
      if (child == null) return false;
      dict = child;
    }
  } on PlistFormatException {
    return false;
  }
  return false;
}

/// Builds `<string>` XML for [text].
String plistString(String text) => '<string>${_escape(text)}</string>';
