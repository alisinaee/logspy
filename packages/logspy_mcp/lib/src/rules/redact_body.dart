// GENERATED CODE. DO NOT EDIT BY HAND.
// Copied by tool/gen_settings.dart from packages/logspy/lib/src/rules/redact_body.dart.
// Formatted here at 80 columns.
// ignore_for_file: curly_braces_in_flow_control_structures

/// Hides secrets in the recorded copy of bodies and URLs. Nothing here touches
/// what the app sends or receives.
library;

import 'dart:convert';

/// The text that replaces a secret.
const String redacted = '<redacted>';

/// A last say over a recorded body. See `LogSpyCapture.redactor`.
typedef LogSpyRedactor = String? Function(String body, Uri url);

/// Names whose values are secret. Case, `_` and `-` do not count: with
/// `access_token`, also `accessToken` and `Access-Token` are secret.
class SecretNames {
  /// Creates the set from [names] in any spelling.
  SecretNames(Iterable<String> names)
    : _plain = {for (final n in names) _plainOf(n)};

  final Set<String> _plain;
  // The rows of a list repeat the same few names.
  final Map<String, bool> _known = {};

  static final RegExp _separators = RegExp('[_-]');
  static String _plainOf(String name) =>
      name.toLowerCase().replaceAll(_separators, '');

  /// Whether the value of [name] is secret.
  bool contains(String name) =>
      _known[name] ??= _plain.contains(_plainOf(name));
}

/// [body] with the values of [keys] replaced, then passed through [patterns]
/// and [redactor].
///
/// [keys] match names in any spelling, see [SecretNames].
///
/// Only JSON, form-encoded and multipart-field text is changed by [keys].
/// Everything else in the text stays byte for byte. When [redactor] throws the
/// whole body becomes `<redacted>`.
String? redactBody(
  String? body, {
  required Uri url,
  required Set<String> keys,
  String Function(String body)? patterns,
  LogSpyRedactor? redactor,
  String? contentType,
}) {
  if (body == null || body.isEmpty) return body;
  var out = body;
  if (keys.isNotEmpty) {
    try {
      out = _redactKeys(body, SecretNames(keys), contentType);
    } catch (_) {
      return redacted;
    }
  }
  if (patterns != null) {
    try {
      out = patterns(out);
    } catch (_) {
      return redacted;
    }
  }
  if (redactor == null) return out;
  try {
    return redactor(out, url) ?? out;
  } catch (_) {
    return redacted;
  }
}

// JSON, also behind a socket.io style packet number such as `42["auth",{…}]`.
final RegExp _jsonStart = RegExp(r'^\uFEFF?\s*(\d+(/[^,\[{]*,)?\d*)?[\[{]');
final RegExp _formStart = RegExp(r'^[^=&\s<>{}\[\]"]*(\[[^\]=&\s]*\])*=');

String _redactKeys(String body, SecretNames keys, String? contentType) {
  if (body.startsWith('data:')) return body;
  final type = (contentType ?? '').toLowerCase();
  if (type.startsWith('multipart/')) {
    return body.startsWith('--')
        ? _redactParts(body, keys)
        : _redactLines(body, keys);
  }
  // The text's own shape goes before the label: Dio records a form given as a
  // map as JSON, and labels a form given as a string as JSON.
  if (_jsonStart.hasMatch(body)) return _redactJson(body, keys);
  if (_formStart.hasMatch(body)) {
    return body.contains('\n')
        ? _redactLines(body, keys, pairs: true)
        : _redactPairs(body, keys);
  }
  if (type.contains('json')) return _redactJson(body, keys);
  if (type.contains('urlencoded')) return _redactPairs(body, keys);
  return body;
}

String _decode(String text) {
  try {
    return Uri.decodeQueryComponent(text);
  } catch (_) {
    return text;
  }
}

/// `a=1&password=2`.
String _redactPairs(String text, SecretNames names) {
  var changed = false;
  final parts = text.split('&');
  for (var i = 0; i < parts.length; i++) {
    final equals = parts[i].indexOf('=');
    if (equals < 0 || equals == parts[i].length - 1) continue;
    if (!names.contains(_decode(parts[i].substring(0, equals)))) continue;
    parts[i] = '${parts[i].substring(0, equals + 1)}$redacted';
    changed = true;
  }
  return changed ? parts.join('&') : text;
}

final RegExp _fieldLine = RegExp(r'^([^=\r\n]{1,128})=');

/// The `name=value` lines LOGSPY writes for multipart fields. A secret value
/// with line breaks is dropped up to the next field. With [pairs] a line can
/// also hold more fields, as in `a=1&password=2`.
String _redactLines(String text, SecretNames names, {bool pairs = false}) {
  final out = <String>[];
  var hiding = false;
  var changed = false;
  for (final line in text.split('\n')) {
    final match = _fieldLine.firstMatch(line);
    if (match != null) {
      // A file line names the file, not its content.
      hiding = names.contains(match[1]!) && !line.startsWith('@', match.end);
      if (hiding) {
        changed = true;
        out.add('${match[0]}$redacted');
        continue;
      }
    } else if (hiding) {
      continue;
    }
    final kept = pairs ? _redactPairs(line, names) : line;
    if (kept != line) {
      changed = true;
      // The value may go on in the next line.
      hiding = kept.endsWith(redacted);
    }
    out.add(kept);
  }
  return changed ? out.join('\n') : text;
}

final RegExp _part = RegExp(
  r'((?:^|\r?\n)content-disposition:(?![^\r\n]*\bfilename=)[^\r\n]*\bname="([^"]*)"[^\r\n]*\r?\n(?:[^\r\n]+\r?\n)*\r?\n)([\s\S]*?)(?=\r?\n--|$)',
  caseSensitive: false,
);

/// A raw multipart body. File parts carry a `filename` and are not matched.
String _redactParts(String text, SecretNames names) => text.replaceAllMapped(
  _part,
  (m) => names.contains(m[2]!) ? '${m[1]}$redacted' : m[0]!,
);

const int _quote = 0x22, _backslash = 0x5c, _colon = 0x3a, _comma = 0x2c;
const int _openBrace = 0x7b,
    _closeBrace = 0x7d,
    _openBracket = 0x5b,
    _closeBracket = 0x5d;

bool _isSpace(int c) => c == 0x20 || c == 0x09 || c == 0x0a || c == 0x0d;

int _skipSpace(String s, int i) {
  while (i < s.length && _isSpace(s.codeUnitAt(i))) {
    i++;
  }
  return i;
}

/// The index after the string that opens at [start], or the end of [s].
int _stringEnd(String s, int start) {
  var i = start + 1;
  while (i < s.length) {
    final c = s.codeUnitAt(i);
    if (c == _backslash) {
      i += 2;
      continue;
    }
    if (c == _quote) return i + 1;
    i++;
  }
  return s.length;
}

/// The index after the value that starts at [start].
int _valueEnd(String s, int start) {
  final first = s.codeUnitAt(start);
  if (first == _quote) return _stringEnd(s, start);
  var i = start;
  if (first == _openBrace || first == _openBracket) {
    var depth = 0;
    while (i < s.length) {
      final c = s.codeUnitAt(i);
      if (c == _quote) {
        i = _stringEnd(s, i);
        continue;
      }
      if (c == _openBrace || c == _openBracket) depth++;
      if ((c == _closeBrace || c == _closeBracket) && --depth == 0)
        return i + 1;
      i++;
    }
    return s.length;
  }
  while (i < s.length) {
    final c = s.codeUnitAt(i);
    if (c == _comma || c == _closeBrace || c == _closeBracket || _isSpace(c))
      break;
    i++;
  }
  return i;
}

// Splices the text instead of decoding and encoding it again, so key order,
// numbers and spacing survive, and cut-off JSON is still covered.
String _redactJson(String s, SecretNames keys) {
  StringBuffer? out;
  var copied = 0;
  var i = 0;
  while (i < s.length) {
    i = s.indexOf('"', i);
    if (i < 0) break;
    final end = _stringEnd(s, i);
    final colon = _skipSpace(s, end);
    if (colon >= s.length || s.codeUnitAt(colon) != _colon) {
      i = end;
      continue;
    }
    var key = s.substring(i + 1, end - 1);
    if (key.contains(r'\')) {
      try {
        key = jsonDecode(s.substring(i, end)) as String;
      } catch (_) {}
    }
    final value = _skipSpace(s, colon + 1);
    if (!keys.contains(key) || value >= s.length) {
      i = colon + 1;
      continue;
    }
    final valueEnd = _valueEnd(s, value);
    if (valueEnd == value) {
      i = colon + 1;
      continue;
    }
    (out ??= StringBuffer())
      ..write(s.substring(copied, value))
      ..write('"$redacted"');
    copied = i = valueEnd;
  }
  if (out == null) return s;
  out.write(s.substring(copied));
  return out.toString();
}

/// [url] with the values of the [names] query parameters replaced, in the query
/// and in a `#a=b` fragment. A password in the user info is hidden too.
Uri redactUrl(Uri url, Set<String> names) {
  final hasUserPass = url.userInfo.contains(':');
  if (names.isEmpty && !hasUserPass) return url;
  try {
    var out = url;
    if (names.isNotEmpty) {
      final secret = SecretNames(names);
      if (url.hasQuery) {
        final query = _redactPairs(url.query, secret);
        if (query != url.query) out = out.replace(query: query);
      }
      if (url.hasFragment) {
        final fragment = _redactPairs(url.fragment, secret);
        if (fragment != url.fragment) out = out.replace(fragment: fragment);
      }
    }
    if (hasUserPass) {
      out = out.replace(userInfo: '${url.userInfo.split(':').first}:$redacted');
    }
    return out;
  } catch (_) {
    return Uri(scheme: url.scheme, host: url.host, path: '/$redacted');
  }
}

/// [text] with `?name=value` pairs and URL user-info passwords hidden, for
/// URLs quoted inside headers (`Referer`, `Location`), routes and errors.
String redactUrlsInText(String text, Set<String> names) {
  var out = text;
  if (out.contains('://') && out.contains('@')) {
    out = out.replaceAllMapped(
      _userInfoInText,
      (m) => '${m[1]}://${m[2]}:$redacted@',
    );
  }
  if (names.isEmpty || !out.contains('=')) return out;
  final secret = SecretNames(names);
  return out.replaceAllMapped(
    _pairInText,
    (m) => secret.contains(_decode(m[2]!)) ? '${m[1]}$redacted' : m[0]!,
  );
}

final RegExp _userInfoInText = RegExp(
  r'(https?|wss?)://([^:/?#\s@]+):[^/?#\s@]+@',
  caseSensitive: false,
);
final RegExp _pairInText = RegExp(
  r'''([?&#;]([^=?&#;\s'"<>,)]+)=)[^&#;\s'"<>,)]+''',
);
