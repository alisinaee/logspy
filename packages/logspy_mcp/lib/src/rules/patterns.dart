// GENERATED CODE. DO NOT EDIT BY HAND.
// Copied by tool/gen_settings.dart from packages/logspy/lib/src/rules/patterns.dart.
// Formatted here at 80 columns.
// ignore_for_file: curly_braces_in_flow_control_structures

/// Secrets found by their shape in any text: tokens, `name=value` pairs, card
/// numbers. Every pattern reads the text once, so megabytes are fine. None
/// uses a lookbehind: Safari before 16.4 cannot read one.
library;

import 'redact_body.dart';

/// A kind of secret LOGSPY finds in text. See `LogSpyCapture.redactPatterns`.
enum LogSpyPattern {
  /// JSON web tokens, signed or not.
  jwt('jwt'),

  /// The credential after `Bearer` or `Basic`.
  authScheme('auth_scheme'),

  /// The value in `name=value`, `name: value` or `"name":"value"`, where the
  /// name is one of the secret names.
  namedValue('named_value'),

  /// The password in `scheme://user:password@host`.
  urlUserinfo('url_userinfo'),

  /// Payment card numbers, checked with the Luhn sum.
  card('card'),

  /// Phone numbers: `+` and 9 to 15 digits, and Iranian `09` numbers. Off by
  /// default.
  phone('phone'),

  /// Iranian national ids with a valid check digit. Off by default.
  iranNationalId('iran_national_id');

  const LogSpyPattern(this.id);

  /// The name the server's privacy policy uses.
  final String id;
}

/// [text] with what [patterns] find replaced by `<redacted>`. [names] are the
/// secret names for [LogSpyPattern.namedValue], in any spelling.
///
/// A `data:` URL is left as it is.
String applyPatterns(
  String text,
  Set<LogSpyPattern> patterns,
  Iterable<String> names,
) {
  if (text.isEmpty || patterns.isEmpty || text.startsWith('data:')) return text;
  if (!text.contains(';base64,')) return _apply(text, patterns, names);
  return text.splitMapJoin(
    _dataUrl,
    onNonMatch: (part) => _apply(part, patterns, names),
  );
}

final RegExp _dataUrl = RegExp(r'data:[\w/+.-]{0,100};base64,[A-Za-z0-9+/=]*');

String _apply(
  String text,
  Set<LogSpyPattern> patterns,
  Iterable<String> names,
) {
  var out = text;
  if (patterns.contains(LogSpyPattern.jwt)) out = _jwt(out);
  if (patterns.contains(LogSpyPattern.authScheme)) out = _authScheme(out);
  if (patterns.contains(LogSpyPattern.namedValue))
    out = _namedValues(out, SecretNames(names));
  if (patterns.contains(LogSpyPattern.urlUserinfo) && out.contains('://')) {
    out = out.replaceAllMapped(_userInfo, (m) => '://${m[1]}:$redacted@');
  }
  return _numbers(out, patterns);
}

/// The [parts] of one log call with the value after a secret name replaced,
/// as in `log('token:', data: token)`: each part is read on its own, so
/// [LogSpyPattern.namedValue] would not see the two together. Nothing, `true`,
/// `false` and `''` stay.
List<Object?> hideSplitParts(
  List<Object?> parts,
  Set<LogSpyPattern> patterns,
  Iterable<String> names,
) {
  if (parts.length < 2 || !patterns.contains(LogSpyPattern.namedValue))
    return parts;
  final secret = SecretNames(names);
  return [
    for (var i = 0; i < parts.length; i++)
      i > 0 && _namesNext(parts[i - 1], secret) && !_saysNothing(parts[i])
          ? redacted
          : parts[i],
  ];
}

bool _saysNothing(Object? value) =>
    value == null || value is bool || value == '';

// `token`, `my password =`, `got accessToken: `.
bool _namesNext(Object? part, SecretNames names) {
  if (part is! String) return false;
  final text = part.trim();
  var end = text.length;
  if (end == 0) return false;
  final last = text.codeUnitAt(end - 1);
  final separated = last == 0x3a || last == 0x3d;
  if (separated) end = _nameEnd(text, end - 1);
  var start = end;
  while (start > 0 &&
      end - start <= 128 &&
      _isNameChar(text.codeUnitAt(start - 1))) {
    start--;
  }
  if (start == end) return false;
  // Without a `:` or `=`, only the name on its own: not `refresh the token`.
  if (!separated && start > 0) return false;
  return _isSecret(text.substring(start, end), names);
}

// Where the name before the separator at [separator] ends: before blanks and
// the quote of `"name":` or `\"name\":`.
int _nameEnd(String s, int separator) {
  var j = separator - 1;
  while (j >= 0 && _isBlank(s.codeUnitAt(j))) {
    j--;
  }
  if (j >= 0 && (s.codeUnitAt(j) == _quote || s.codeUnitAt(j) == _apostrophe)) {
    j--;
    while (j >= 0 && s.codeUnitAt(j) == _backslash) {
      j--;
    }
  }
  return j + 1;
}

// Also `auth.token`: the last part of a dotted name counts.
bool _isSecret(String name, SecretNames names) {
  if (names.contains(name)) return true;
  final dot = name.lastIndexOf('.');
  return dot >= 0 && names.contains(name.substring(dot + 1));
}

/// Splices replacements into a text without copying it when there are none.
class _Edit {
  _Edit(this.text);

  final String text;
  StringBuffer? _out;
  int _copied = 0;

  void replace(int start, int end) {
    (_out ??= StringBuffer())
      ..write(text.substring(_copied, start))
      ..write(redacted);
    _copied = end;
  }

  String get result {
    final out = _out;
    if (out == null) return text;
    out.write(text.substring(_copied));
    return out.toString();
  }
}

bool _isDigit(int c) => c >= 0x30 && c <= 0x39;
bool _isLetter(int c) => (c | 0x20) >= 0x61 && (c | 0x20) <= 0x7a;
bool _isAlnum(int c) => _isDigit(c) || _isLetter(c);

// A base64url character.
bool _isToken(int c) => _isAlnum(c) || c == 0x5f || c == 0x2d;

int _tokenEnd(String s, int i) {
  while (i < s.length && _isToken(s.codeUnitAt(i))) {
    i++;
  }
  return i;
}

String _jwt(String s) {
  final edit = _Edit(s);
  var from = 0;
  while (true) {
    final start = s.indexOf('eyJ', from);
    if (start < 0) break;
    final first = _tokenEnd(s, start);
    from = first;
    if (!s.startsWith('.eyJ', first)) continue;
    var end = _tokenEnd(s, first + 1);
    var more = 0;
    // The signature, which may be empty, or the other parts of a JWE.
    while (more < 3 && end < s.length && s.codeUnitAt(end) == 0x2e) {
      end = _tokenEnd(s, end + 1);
      more++;
    }
    if (more == 0) continue;
    edit.replace(start, end);
    from = end;
  }
  return edit.result;
}

final RegExp _scheme = RegExp(
  r'(bearer|basic)( +)([A-Za-z0-9._~+/=-]+)',
  caseSensitive: false,
);
final RegExp _notPlain = RegExp(r'[0-9._~+/=-]');
final RegExp _upper = RegExp('[A-Z]');
final RegExp _lower = RegExp('[a-z]');

String _authScheme(String s) => s.replaceAllMapped(_scheme, (m) {
  var value = m[3]!;
  // A full stop ends the sentence, not the credential.
  var end = value.length;
  while (end > 0 && value.codeUnitAt(end - 1) == 0x2e) {
    end--;
  }
  final stops = value.substring(end);
  value = value.substring(0, end);
  if (value.length < 8) return m[0]!;
  final rest = value.substring(1);
  // Prose such as `Bearer authentication failed` stays.
  final secret =
      value.contains(_notPlain) ||
      rest.contains(_upper) && rest.contains(_lower);
  return secret ? '${m[1]}${m[2]}$redacted$stops' : m[0]!;
});

const int _tab = 0x09, _newline = 0x0a, _return = 0x0d, _space = 0x20;
const int _quote = 0x22, _apostrophe = 0x27, _backslash = 0x5c;

bool _isBlank(int c) => c == _space || c == _tab;
bool _isNameChar(int c) => _isToken(c) || c == 0x2e;

// What ends a value without quotes: space, `,` `;` `&` `}` `]` `)`.
bool _endsBare(int c) =>
    c == _space ||
    (c >= _tab && c <= _return) ||
    c == 0x2c ||
    c == 0x3b ||
    c == 0x26 ||
    c == 0x7d ||
    c == 0x5d ||
    c == 0x29;

// Their value is the whole line.
const Set<String> _wholeLine = {
  'authorization',
  'proxyauthorization',
  'cookie',
  'setcookie',
};
final RegExp _separators = RegExp('[_-]');

String _namedValues(String s, SecretNames names) {
  final edit = _Edit(s);
  final length = s.length;
  for (var i = 0; i < length; i++) {
    final separator = s.codeUnitAt(i);
    if (separator != 0x3a && separator != 0x3d) continue;
    // The scheme of a URL.
    if (separator == 0x3a && s.startsWith('//', i + 1)) continue;

    // The name, backwards: `name=`, `name :`, `"name":`, `\"name\":`.
    final nameEnd = _nameEnd(s, i);
    var j = nameEnd - 1;
    while (j >= 0 && nameEnd - j <= 128 && _isNameChar(s.codeUnitAt(j))) {
      j--;
    }
    final nameStart = j + 1;
    if (nameStart == nameEnd) continue;
    var name = s.substring(nameStart, nameEnd);
    if (!_isSecret(name, names)) continue;
    name = name.substring(name.lastIndexOf('.') + 1);

    var start = i + 1;
    while (start < length && _isBlank(s.codeUnitAt(start))) {
      start++;
    }
    var quote = start;
    while (quote < length && s.codeUnitAt(quote) == _backslash) {
      quote++;
    }
    if (quote < length &&
        (s.codeUnitAt(quote) == _quote || s.codeUnitAt(quote) == _apostrophe)) {
      final from = quote + 1;
      final end = _closingQuote(s, from, s.codeUnitAt(quote), quote - start);
      if (end > from && !s.startsWith(redacted, from)) {
        edit.replace(from, end);
        i = end - 1;
      }
      continue;
    }
    if (start >= length) continue;

    final first = s.codeUnitAt(start);
    var end = start;
    // `?cookie=a&page=1` is a query, where the value ends at the `&`.
    final inQuery =
        separator == 0x3d &&
        nameStart > 0 &&
        (s.codeUnitAt(nameStart - 1) == 0x3f ||
            s.codeUnitAt(nameStart - 1) == 0x26);
    if (s.startsWith(redacted, start) || s.startsWith('%3Credacted%3E', start))
      continue;
    if (first == 0x7b || first == 0x5b) {
      end = _blockEnd(s, start);
      // Nothing in it.
      if (end - start <= 2) continue;
    } else if (!inQuery &&
        _wholeLine.contains(name.toLowerCase().replaceAll(_separators, ''))) {
      while (end < length &&
          s.codeUnitAt(end) != _newline &&
          s.codeUnitAt(end) != _return) {
        end++;
      }
      while (end > start && _isBlank(s.codeUnitAt(end - 1))) {
        end--;
      }
    } else {
      while (end < length && !_endsBare(s.codeUnitAt(end))) {
        end++;
      }
    }
    if (end == start) continue;
    final size = end - start;
    if ((size == 4 || size == 5) &&
        const {'null', 'true', 'false'}.contains(s.substring(start, end))) {
      continue;
    }
    edit.replace(start, end);
    i = end - 1;
  }
  return edit.result;
}

/// Where the quoted value that starts at [from] ends. With [escapes]
/// backslashes before its quote, as in JSON inside a string, it ends at a
/// quote with that many; a quote inside the value has more.
int _closingQuote(String s, int from, int quote, int escapes) {
  var slashes = 0;
  for (var i = from; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    if (c == _backslash) {
      slashes++;
      continue;
    }
    if (c == quote && slashes % (2 * escapes + 2) == escapes)
      return i - escapes;
    slashes = 0;
  }
  return s.length;
}

/// The index after the `{…}` or `[…]` that opens at [start].
int _blockEnd(String s, int start) {
  var depth = 0;
  for (var i = start; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    if (c == _quote) {
      i = _closingQuote(s, i + 1, _quote, 0);
    } else if (c == 0x7b || c == 0x5b) {
      depth++;
    } else if ((c == 0x7d || c == 0x5d) && --depth == 0) {
      return i + 1;
    }
  }
  return s.length;
}

final RegExp _userInfo = RegExp(r'''://([^:/?#\s@"'<>]*):[^/?#\s"']*@''');

/// Card numbers, phone numbers and national ids.
String _numbers(String s, Set<LogSpyPattern> patterns) {
  final card = patterns.contains(LogSpyPattern.card);
  final phone = patterns.contains(LogSpyPattern.phone);
  final national = patterns.contains(LogSpyPattern.iranNationalId);
  if (!card && !phone && !national) return s;
  final edit = _Edit(s);
  final length = s.length;

  bool letterBefore(int start) {
    if (start == 0) return false;
    final c = s.codeUnitAt(start - 1);
    return _isLetter(c) || c == 0x2e;
  }

  // A full stop at the end of a sentence is not a decimal point.
  bool letterAfter(int end) {
    if (end >= length) return false;
    final c = s.codeUnitAt(end);
    return _isLetter(c) ||
        c == 0x2e && end + 1 < length && _isAlnum(s.codeUnitAt(end + 1));
  }

  var i = 0;
  while (i < length) {
    if (!_isDigit(s.codeUnitAt(i))) {
      i++;
      continue;
    }
    // Digits with single spaces or dashes between them, as groups.
    final start = i;
    final groups = <(int, int)>[];
    var digits = 0;
    var group = i;
    while (true) {
      while (i < length && _isDigit(s.codeUnitAt(i))) {
        i++;
      }
      groups.add((group, i));
      digits += i - group;
      if (i + 1 < length &&
          (s.codeUnitAt(i) == _space || s.codeUnitAt(i) == 0x2d) &&
          _isDigit(s.codeUnitAt(i + 1))) {
        group = ++i;
        continue;
      }
      break;
    }
    if (digits < 9) continue;
    final end = i;
    final glued = letterBefore(start) || letterAfter(end);
    if (card && !glued && _isCard(s, start, end, digits)) {
      edit.replace(start, end);
      continue;
    }
    if (phone && !letterAfter(end)) {
      if (start > 0 && s.codeUnitAt(start - 1) == 0x2b && digits <= 15) {
        edit.replace(start - 1, end);
        continue;
      }
      if (!glued && digits == 11 && s.startsWith('09', start)) {
        edit.replace(start, end);
        continue;
      }
    }
    // One group on its own, next to other numbers.
    for (final (from, to) in groups) {
      if (letterBefore(from) || letterAfter(to)) continue;
      final size = to - from;
      if (card && groups.length > 1 && _isCard(s, from, to, size) ||
          phone && size == 11 && s.startsWith('09', from) ||
          national && size == 10 && _isNationalId(s, from)) {
        edit.replace(from, to);
      }
    }
  }
  return edit.result;
}

// 13 to 19 digits that start with 2 to 6 and pass the Luhn sum. A time in
// milliseconds starts with 1.
bool _isCard(String s, int start, int end, int digits) {
  if (digits < 13 || digits > 19) return false;
  final first = s.codeUnitAt(start);
  if (first < 0x32 || first > 0x36) return false;
  var sum = 0;
  var odd = false;
  for (var i = end - 1; i >= start; i--) {
    final c = s.codeUnitAt(i);
    if (!_isDigit(c)) continue;
    var d = c - 0x30;
    if (odd) d = d * 2 > 9 ? d * 2 - 9 : d * 2;
    sum += d;
    odd = !odd;
  }
  return sum % 10 == 0;
}

bool _isNationalId(String s, int start) {
  var sum = 0;
  var same = true;
  for (var i = 0; i < 9; i++) {
    sum += (s.codeUnitAt(start + i) - 0x30) * (10 - i);
    same = same && s.codeUnitAt(start + i) == s.codeUnitAt(start + i + 1);
  }
  if (same) return false;
  final rest = sum % 11;
  return s.codeUnitAt(start + 9) - 0x30 == (rest < 2 ? rest : 11 - rest);
}
