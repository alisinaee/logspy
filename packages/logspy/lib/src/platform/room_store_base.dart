/// One text that survives a restart of the app.
abstract class RoomStore {
  /// The kept text, or null.
  Future<String?> take();

  /// Replaces the text. An empty one removes it.
  Future<void> keep(String text);
}
