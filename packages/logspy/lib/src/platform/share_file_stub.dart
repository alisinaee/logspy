import 'dart:ui' show Rect;

/// Shares [content] as a text file named [fileName]. [origin] is where an iPad
/// anchors the share sheet.
Future<void> shareTextFile(
  String fileName,
  String content, {
  Rect? origin,
  String mimeType = 'text/plain',
}) async =>
    throw UnsupportedError('Sharing files is not available here.');
