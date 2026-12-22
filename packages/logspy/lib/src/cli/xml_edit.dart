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
bool hasUsesPermission(String content, String name) {
  final value = RegExp.escape(name);
  return RegExp('<uses-permission\\b[^>]*android:name\\s*=\\s*(?:"$value"|\'$value\')')
      .hasMatch(maskXmlComments(content));
}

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

final RegExp _cleartext = RegExp('android:usesCleartextTraffic\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\')');

/// The value of `android:usesCleartextTraffic` in the manifest, or null.
String? cleartextValue(String content) {
  final m = _cleartext.firstMatch(maskXmlComments(content));
  return m == null ? null : m.group(1) ?? m.group(2);
}

/// Whether [value] is a `${placeholder}` or an `@` resource reference, which
/// only the Android build can resolve.
bool isManifestReference(String value) => value.startsWith('@') || value.contains(r'${');

/// Makes sure the manifest sets `android:usesCleartextTraffic="true"`.
///
/// Adds the attribute to an existing `<application>`, or adds
/// `<application android:usesCleartextTraffic="true"/>` inside `<manifest>`.
/// A placeholder or resource reference is left as it is.
XmlEdit ensureCleartext(String content) {
  final value = cleartextValue(content);
  if (value == 'true' || (value != null && isManifestReference(value))) return XmlEdit(content);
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

const String _cleartextName = 'android:usesCleartextTraffic';

// A start tag up to its `>`, which may also appear inside a quoted value.
String _startTag(String name) => '<$name\\b(?:"[^"]*"|\'[^\']*\'|[^>"\'])*>';

/// Makes `<application>` override the main manifest's
/// `android:usesCleartextTraffic`, which the manifest merger otherwise rejects
/// as a conflict. Adds `xmlns:tools` when missing and keeps any names already
/// in `tools:replace`.
XmlEdit ensureCleartextReplace(String content) {
  var masked = maskXmlComments(content);
  final app = RegExp(_startTag('application')).firstMatch(masked);
  if (app == null) return XmlEdit(content);
  var next = content;
  final replace =
      RegExp('tools:replace\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\')').firstMatch(app.group(0)!);
  if (replace == null) {
    final at = app.start + '<application'.length;
    next = next.replaceRange(at, at, ' tools:replace="$_cleartextName"');
  } else {
    final names = replace.group(1) ?? replace.group(2)!;
    if (!names.split(',').any((n) => n.trim() == _cleartextName)) {
      // The closing quote is the last character of the match.
      final at = app.start + replace.end - 1;
      final comma = names.trim().isEmpty ? '' : ',';
      next = next.replaceRange(at, at, '$comma$_cleartextName');
    }
  }
  masked = maskXmlComments(next);
  final root = RegExp(_startTag('manifest')).firstMatch(masked);
  if (root == null) {
    return XmlEdit(content, problem: 'no <manifest> found, edit the file by hand');
  }
  final declared = RegExp(r'xmlns:tools\s*=');
  final application = RegExp(_startTag('application')).firstMatch(masked)!;
  if (!declared.hasMatch(root.group(0)!) && !declared.hasMatch(application.group(0)!)) {
    final at = root.start + '<manifest'.length;
    next = next.replaceRange(at, at, ' xmlns:tools="http://schemas.android.com/tools"');
  }
  return XmlEdit(next);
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
