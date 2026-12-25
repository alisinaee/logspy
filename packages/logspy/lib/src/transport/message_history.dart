import 'dart:collection';

import '../rules/history.dart';

/// The messages the socket keeps for whoever connects later, within limits.
///
/// New messages go into the main queue. When the oldest one leaves it, it is
/// dropped, unless it was added as important (a page step or an error): then
/// it moves to a second queue with limits of its own, so that plain console
/// lines cannot push it out. Everything in the second queue is older than the
/// main queue.
class LogSpyMessageHistory {
  /// Creates an empty history that keeps [limit] messages in the main queue.
  LogSpyMessageHistory({required this.limit});

  /// Most messages in the main queue.
  final int limit;

  /// Most important messages kept after they left the main queue.
  static const int importantLimit = 500;

  // Approximate, in characters of the strings the kept messages hold.
  static const int _importantBudget = 4 * 1024 * 1024;

  final ListQueue<_Kept> _main = ListQueue();
  final ListQueue<_Kept> _important = ListQueue();
  int _mainSize = 0;
  int _importantSize = 0;

  /// Number of messages kept.
  int get length => _important.length + _main.length;

  /// Every kept message, oldest first.
  Iterable<Map<String, Object?>> get messages =>
      _important.followedBy(_main).map((kept) => kept.message);

  /// Keeps [message], and drops what no longer fits.
  void add(Map<String, Object?> message, {bool important = false}) {
    final kept = _Kept(message, historySizeOf(message), important);
    _main.add(kept);
    _mainSize += kept.size;
    _trim();
  }

  /// Replaces every kept message with what [change] makes of it, and counts the
  /// sizes again. For rules that arrive after messages were kept, such as the
  /// server's rules about which secrets to hide.
  void rewrite(Object? Function(Object? message) change) {
    _Kept changed(_Kept kept) {
      final message = change(kept.message)! as Map<String, Object?>;
      return _Kept(message, historySizeOf(message), kept.important);
    }

    final important = [for (final kept in _important) changed(kept)];
    final main = [for (final kept in _main) changed(kept)];
    _important
      ..clear()
      ..addAll(important);
    _main
      ..clear()
      ..addAll(main);
    _importantSize = important.fold(0, (sum, kept) => sum + kept.size);
    _mainSize = main.fold(0, (sum, kept) => sum + kept.size);
    _trim();
  }

  void _trim() {
    // The newest message stays, however large it is.
    while (historyOver(_main.length, _mainSize, limit)) {
      final oldest = _main.removeFirst();
      _mainSize -= oldest.size;
      // One that is larger than the whole budget would only push the others out.
      if (oldest.important && oldest.size <= _importantBudget) {
        _important.add(oldest);
        _importantSize += oldest.size;
      }
    }
    while (_important.length > importantLimit || _importantSize > _importantBudget) {
      _importantSize -= _important.removeFirst().size;
    }
  }
}

class _Kept {
  _Kept(this.message, this.size, this.important);

  final Map<String, Object?> message;
  final int size;
  final bool important;
}
