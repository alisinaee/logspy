// Documented in device_facts_stub.dart.
// ignore_for_file: public_member_api_docs
import 'dart:convert';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:web/web.dart' as web;

import 'device_facts_stub.dart' show DeviceFacts;

export 'device_facts_stub.dart' show DeviceFacts;

/// Reads the `version.json` that `flutter build web` writes next to
/// `index.html`: first beside the assets, which may be on another host, then
/// beside the page.
Future<Map<String, String>> readAppFacts() async {
  final page = Uri.parse(web.document.baseURI);
  final assets = page.resolve(ui_web.assetManager.getAssetUrl(''));
  for (final base in {assets.resolve('..'), page.resolve('.')}) {
    final json = await _fetchJson(base.resolve('version.json'));
    if (json == null) continue;
    return {
      'Name': '${json['app_name'] ?? ''}',
      'Package': '${json['package_name'] ?? ''}',
      'Version': '${json['version'] ?? ''}',
      'Build': '${json['build_number'] ?? ''}',
    };
  }
  throw StateError('version.json was not found');
}

Future<Map<String, Object?>?> _fetchJson(Uri url) async {
  try {
    final response = await web.window.fetch('$url'.toJS, web.RequestInit(cache: 'no-store')).toDart;
    if (!response.ok) return null;
    // A single-page app host may answer with index.html; that fails to parse.
    final decoded = jsonDecode((await response.text().toDart).toDart);
    return decoded is Map ? decoded.cast<String, Object?>() : null;
  } catch (_) {
    return null;
  }
}

Future<DeviceFacts> readDeviceFacts() async {
  final navigator = web.window.navigator;
  final facts = {
    'Browser': browserNameOf(navigator.userAgent),
    'User agent': navigator.userAgent,
    'Language': navigator.language,
    'Platform': navigator.platform,
  }..removeWhere((_, value) => value.isEmpty);
  return (os: null, osVersion: null, facts: facts);
}

/// The browser's name from its user agent. The order matters: most browsers
/// also call themselves Chrome and Safari.
String browserNameOf(String userAgent) {
  const names = [
    ('Firefox', 'firefox'),
    ('SamsungBrowser', 'samsungInternet'),
    ('OPR', 'opera'),
    ('Opera', 'opera'),
    ('Edg', 'edge'),
    ('Chrome', 'chrome'),
    ('Safari', 'safari'),
  ];
  for (final (token, name) in names) {
    if (userAgent.contains(token)) return name;
  }
  return 'unknown';
}
