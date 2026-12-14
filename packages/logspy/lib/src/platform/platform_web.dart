// Documented in platform_stub.dart.
// ignore_for_file: public_member_api_docs
import 'dart:js_interop';

import 'package:web/web.dart' as web;

String get _ua => web.window.navigator.userAgent;

String get osName {
  final ua = _ua;
  if (ua.contains('Android')) return 'android';
  if (RegExp('iPhone|iPad|iPod').hasMatch(ua)) return 'ios';
  if (ua.contains('Mac OS X') && web.window.navigator.maxTouchPoints > 1) return 'ios';
  if (ua.contains('Mac OS X')) return 'macos';
  if (ua.contains('Windows')) return 'windows';
  if (ua.contains('CrOS')) return 'linux';
  if (ua.contains('Linux')) return 'linux';
  return 'unknown';
}

String get osVersion {
  final ua = _ua;
  final patterns = [
    RegExp(r'Android ([\d.]+)'),
    RegExp(r'OS ([\d_]+) like Mac OS X'),
    RegExp(r'Mac OS X ([\d_.]+)'),
    RegExp(r'Windows NT ([\d.]+)'),
  ];
  for (final p in patterns) {
    final m = p.firstMatch(ua);
    if (m != null) return m.group(1)!.replaceAll('_', '.');
  }
  return '';
}

bool get isWeb => true;

bool get pageIsHttps => web.window.location.protocol == 'https:';

String get pageUrl => web.window.location.href;

String get runtimeDescription => _ua;

List<int>? zlibDeflate(List<int> bytes) => null;

bool browserDownload(String fileName, String content, String mimeType) {
  try {
    final blob = web.Blob(
      [content.toJS].toJS,
      web.BlobPropertyBag(type: mimeType),
    );
    final url = web.URL.createObjectURL(blob);
    final anchor = web.HTMLAnchorElement()
      ..href = url
      ..download = fileName
      ..style.display = 'none';
    web.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    web.URL.revokeObjectURL(url);
    return true;
  } catch (_) {
    return false;
  }
}

String? saveToDownloads(String fileName, String content) => null;
