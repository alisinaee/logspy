/// Where the tail of a run is kept: a file on native platforms, local storage
/// on the web.
library;

export 'last_run_store_web.dart' if (dart.library.io) 'last_run_store_io.dart';
