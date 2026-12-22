/// Rebuilds a `package:http` response around a recorded body stream.
library;

export 'http_response_stub.dart' if (dart.library.io) 'http_response_io.dart';
