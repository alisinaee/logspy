/// Hands a text file to the platform's share sheet or save dialog.
///
/// share_plus reaches `dart:io` on the web, where LOGSPY starts a browser
/// download instead, so it is only imported on native platforms.
library;

export 'share_file_stub.dart' if (dart.library.io) 'share_file_io.dart';
