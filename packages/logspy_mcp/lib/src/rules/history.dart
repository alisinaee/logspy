// GENERATED CODE. DO NOT EDIT BY HAND.
// Copied by tool/gen_settings.dart from packages/logspy/lib/src/rules/history.dart.
// Formatted here at 80 columns.
// ignore_for_file: curly_braces_in_flow_control_structures

/// Which messages the device keeps for a panel that joins later. Pure Dart, so
/// the server's Lab runs the same rules.
library;

/// Most messages the device keeps for a panel that joins later.
const int logspyHistoryLimit = 5000;

/// Most characters, roughly, those messages may hold.
const int logspyHistoryBudget = 24 * 1024 * 1024;

/// Whether the oldest of [length] kept messages of [size] characters must go.
bool historyOver(int length, int size, [int limit = logspyHistoryLimit]) =>
    length > limit || (size > logspyHistoryBudget && length > 1);

/// Rough size of a message: string lengths, a few units for anything else.
int historySizeOf(Object? value) {
  if (value is String) return value.length;
  var size = 8;
  if (value is Map) {
    for (final item in value.values) {
      size += historySizeOf(item);
    }
  } else if (value is Iterable) {
    for (final item in value) {
      size += historySizeOf(item);
    }
  }
  return size;
}
