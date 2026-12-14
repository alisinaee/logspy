/// Careful string edits for Android manifest files. Pure Dart: existing text
/// is never rewritten, only small pieces are inserted.
library;

/// Replaces XML comments with spaces so searches ignore them. Offsets and
/// line breaks are preserved.
String maskXmlComments(String s) => s.replaceAllMapped(
      RegExp(r'<!--.*?-->', dotAll: true),
      (m) => m.group(0)!.replaceAll(RegExp(r'[^\r\n]'), ' '),
    );

/// Result of a manifest edit.
class XmlEdit {
  /// Creates a result.
  const XmlEdit(this.content, {this.problem});

  /// The (possibly unchanged) file content.
  final String content;

  /// Set when the file could not be edited and why.
  final String? problem;
}

String _newline(String s) => s.contains('\r\n') ? '\r\n' : '\n';

String _childIndent(String masked) {
  final m = RegExp(
    r'^([ \t]*)<(uses-permission|uses-feature|application|queries|permission)\b',
    multiLine: true,
  ).firstMatch(masked);
  return m?.group(1) ?? '    ';
}

XmlEdit _insertBeforeClose(String content, String line) {
  final masked = maskXmlComments(content);
  final close = masked.lastIndexOf('</manifest>');
  if (close < 0) {
    return XmlEdit(content, problem: 'no </manifest> found, edit the file by hand');
  }
  final nl = _newline(content);
  final text = '${_childIndent(masked)}$line$nl';
  final lineStart = content.lastIndexOf('\n', close - 1) + 1;
  if (content.substring(lineStart, close).trim().isEmpty) {
    return XmlEdit(content.replaceRange(lineStart, lineStart, text));
  }
  return XmlEdit(content.replaceRange(close, close, '$nl$text'));
}

/// Whether the manifest declares the permission [name].
bool hasUsesPermission(String content, String name) =>
    RegExp('<uses-permission\\b[^>]*android:name\\s*=\\s*"${RegExp.escape(name)}"')
        .hasMatch(maskXmlComments(content));

/// Adds `<uses-permission android:name="…INTERNET"/>` before `<application`.
XmlEdit ensureInternetPermission(String content) {
  const name = 'android.permission.INTERNET';
  if (hasUsesPermission(content, name)) return XmlEdit(content);
  final line = '<uses-permission android:name="$name"/>';
  final masked = maskXmlComments(content);
  final app = RegExp(r'<application\b').firstMatch(masked);
  if (app == null) return _insertBeforeClose(content, line);
  final nl = _newline(content);
  final lineStart = content.lastIndexOf('\n', app.start - 1) + 1;
  final prefix = content.substring(lineStart, app.start);
  if (prefix.trim().isEmpty) {
    return XmlEdit(content.replaceRange(lineStart, lineStart, '$prefix$line$nl'));
  }
  return XmlEdit(content.replaceRange(app.start, app.start, '$line$nl'));
}

final RegExp _cleartext = RegExp(r'android:usesCleartextTraffic\s*=\s*"(\w+)"');

/// The value of `android:usesCleartextTraffic` in the manifest, or null.
String? cleartextValue(String content) => _cleartext.firstMatch(maskXmlComments(content))?.group(1);

/// Makes sure the manifest sets `android:usesCleartextTraffic="true"`.
///
/// Adds the attribute to an existing `<application>`, or adds
/// `<application android:usesCleartextTraffic="true"/>` inside `<manifest>`.
XmlEdit ensureCleartext(String content) {
  final value = cleartextValue(content);
  if (value == 'true') return XmlEdit(content);
  final masked = maskXmlComments(content);
  if (value != null) {
    final m = _cleartext.firstMatch(masked)!;
    return XmlEdit(content.replaceRange(m.start, m.end, 'android:usesCleartextTraffic="true"'));
  }
  final app = RegExp(r'<application\b').firstMatch(masked);
  if (app != null) {
    return XmlEdit(content.replaceRange(app.end, app.end, ' android:usesCleartextTraffic="true"'));
  }
  return _insertBeforeClose(content, '<application android:usesCleartextTraffic="true"/>');
}

/// The standard shape of a Flutter debug or profile manifest. Cleartext is
/// added to it by the setup plan.
String standardVariantManifest() =>
    '<manifest xmlns:android="http://schemas.android.com/apk/res/android">\n'
    '    <!-- The INTERNET permission is required for development. Specifically,\n'
    '         the Flutter tool needs it to communicate with the running application\n'
    '         to allow setting breakpoints, to provide hot reload, etc.\n'
    '    -->\n'
    '    <uses-permission android:name="android.permission.INTERNET"/>\n'
    '</manifest>\n';
