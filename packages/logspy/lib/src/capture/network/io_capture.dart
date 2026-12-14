/// `dart:io` HttpClient capture on native platforms; nothing on the web.
library;

export 'io_capture_stub.dart' if (dart.library.io) 'io_capture_io.dart';
