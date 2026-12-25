import 'dart:async';

import 'package:logspy/src/platform/room_store_base.dart';

/// A [RoomStore] in memory, which can be made to fail or to hang.
class MemoryRoomStore extends RoomStore {
  MemoryRoomStore({this.text, this.broken = false, this.hangs = false});

  String? text;
  final bool broken;
  final bool hangs;

  @override
  Future<String?> take() {
    if (hangs) return Completer<String?>().future;
    if (broken) return Future.error(StateError('broken'));
    final taken = text;
    text = null;
    return Future.value(taken);
  }

  @override
  Future<void> keep(String text) async {
    if (broken) throw StateError('broken');
    this.text = text;
  }
}
