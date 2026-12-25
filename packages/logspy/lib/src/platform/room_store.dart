/// Where the room's address is kept between runs: a file on native platforms,
/// the tab's session storage on the web.
library;

export 'room_store_web.dart' if (dart.library.io) 'room_store_io.dart';
