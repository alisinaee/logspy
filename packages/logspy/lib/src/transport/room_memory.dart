import 'dart:async';
import 'dart:convert';

import '../platform/room_store_base.dart';

/// Remembers the room of the last run, so a restarted app keeps its address
/// and a shared debug link keeps working. The room secret is never stored.
class LogSpyRoomMemory {
  /// Creates a memory for one [server]. [locked] says whether the room has a
  /// secret; a room made with the other choice is not used again.
  LogSpyRoomMemory({
    required RoomStore store,
    required this.server,
    required this.locked,
    DateTime Function() now = DateTime.now,
  })  : _store = store,
        _now = now;

  /// How long a room is used again, counted from when it was made, not from
  /// when it was last used. Whoever has the link can watch the device, so a
  /// shared link must stop working after a while.
  static const Duration maxAge = Duration(hours: 24);

  static const Duration _wait = Duration(seconds: 1);

  /// The server the rooms are on.
  final String server;

  /// Whether a room secret is set.
  final bool locked;

  final RoomStore _store;
  final DateTime Function() _now;

  /// The room address of the last run, or null when there is none to use.
  Future<String?> recall() async {
    try {
      // Only the read is timed out: a late answer must not write anything back.
      final text = await _store.take().timeout(_wait);
      if (text == null) return null;
      final record = jsonDecode(text);
      if (record is! Map) return null;
      final address = record['address'];
      final made = record['made'];
      if (record['server'] != server || record['locked'] != locked) return null;
      if (address is! String || address.isEmpty || made is! int) return null;
      final age = _now().millisecondsSinceEpoch - made;
      if (age < 0 || age > maxAge.inMilliseconds) return null;
      // The web store hands a text out only once.
      unawaited(_keep(text));
      return address;
    } catch (_) {
      return null;
    }
  }

  /// Remembers [address], a room that was just made.
  Future<void> save(String address) => _keep(jsonEncode({
        'server': server,
        'locked': locked,
        'address': address,
        'made': _now().millisecondsSinceEpoch,
      }));

  /// Forgets the room.
  Future<void> forget() => _keep('');

  Future<void> _keep(String text) async {
    try {
      await _store.keep(text);
    } catch (_) {
      // The next run makes a new room.
    }
  }
}
