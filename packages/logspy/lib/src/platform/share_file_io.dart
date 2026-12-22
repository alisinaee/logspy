// Documented in share_file_stub.dart.
// ignore_for_file: public_member_api_docs
import 'dart:convert';
import 'dart:ui' show Rect;

import 'package:share_plus/share_plus.dart';

Future<void> shareTextFile(
  String fileName,
  String content, {
  Rect? origin,
  String mimeType = 'text/plain',
}) async {
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile.fromData(utf8.encode(content), mimeType: mimeType, name: fileName)],
      fileNameOverrides: [fileName],
      sharePositionOrigin: origin,
    ),
  );
}
