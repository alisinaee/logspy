// Documented in share_file_stub.dart.
// ignore_for_file: public_member_api_docs
import 'dart:io';
import 'dart:ui' show Rect;

import 'package:share_plus/share_plus.dart';

Future<void> shareTextFile(
  String fileName,
  String content, {
  Rect? origin,
  String mimeType = 'text/plain',
}) async {
  final safeName = fileName.replaceAll(RegExp(r'[/\\]'), '_');
  final dir = await Directory.systemTemp.createTemp('logspy_export_');
  final file = File('${dir.path}/$safeName');
  await file.writeAsString(content);
  // Compatible with share_plus 7.2+ through 13.x (11+ delegates to SharePlus.instance.share).
  // ignore: deprecated_member_use
  await Share.shareXFiles(
    [XFile(file.path, mimeType: mimeType, name: safeName)],
    sharePositionOrigin: origin,
  );
}
