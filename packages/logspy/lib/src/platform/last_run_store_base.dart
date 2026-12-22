/// Named texts that survive a restart. Writes replace a text as a whole.
abstract class LastRunStore {
  /// The text in [slot], or null.
  Future<String?> read(String slot);

  /// Replaces the text in [slot].
  Future<void> write(String slot, String text);

  /// Removes [slot].
  Future<void> delete(String slot);

  /// Most UTF-8 bytes worth keeping here.
  int get maxBytes;
}
