// Documented in platform_stub.dart.
// ignore_for_file: public_member_api_docs
import 'dart:io';

String get osName => Platform.operatingSystem;

String get osVersion {
  final match = RegExp(r'\d+(\.\d+)*').firstMatch(Platform.operatingSystemVersion);
  return match?.group(0) ?? '';
}

bool get isWeb => false;

bool get pageIsHttps => false;

String get pageUrl => '';

String get runtimeDescription => 'Dart ${Platform.version.split(' ').first}';

List<int>? zlibDeflate(List<int> bytes) => zlib.encode(bytes);

bool browserDownload(String fileName, String content, String mimeType) => false;

String? saveToDownloads(String fileName, String content) {
  try {
    final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    if (home == null) return null;
    final dir = Directory('$home${Platform.pathSeparator}Downloads');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final file = File('${dir.path}${Platform.pathSeparator}$fileName');
    file.writeAsStringSync(content);
    return file.path;
  } catch (_) {
    return null;
  }
}
