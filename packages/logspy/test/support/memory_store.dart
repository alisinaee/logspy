import 'package:logspy/src/platform/last_run_store_base.dart';

class MemoryStore extends LastRunStore {
  MemoryStore({this.maxBytes = 1024 * 1024});

  @override
  final int maxBytes;

  final Map<String, String> slots = {};
  int writes = 0;
  bool failWrites = false;

  @override
  Future<String?> read(String slot) async => slots[slot];

  @override
  Future<void> write(String slot, String text) async {
    if (failWrites) throw StateError('full');
    writes++;
    slots[slot] = text;
  }

  @override
  Future<void> delete(String slot) async => slots.remove(slot);
}
