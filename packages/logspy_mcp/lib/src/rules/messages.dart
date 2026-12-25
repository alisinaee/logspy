// GENERATED CODE. DO NOT EDIT BY HAND.
// Copied by tool/gen_settings.dart from packages/logspy/lib/src/rules/messages.dart.
// Formatted here at 80 columns.
// ignore_for_file: curly_braces_in_flow_control_structures

import 'ids.dart';

/// Builds the `{ role, type, data }` message the panel reads.
///
/// Like the JS SDK, `data` gets a random `id` first and the payload's own
/// `id` (network requests) wins.
Map<String, Object?> makeMessage(
  String type,
  Map<String, Object?> data, {
  bool withId = true,
}) {
  return {
    'role': 'client',
    'type': type,
    'data': {if (withId) 'id': randomId(), ...data},
  };
}

/// Wraps a message for every peer in the room.
Map<String, Object?> broadcastFrame(Map<String, Object?> message) => {
  'type': 'broadcast',
  'content': {'data': message},
};

/// Wraps a message for one peer.
Map<String, Object?> unicastFrame(
  Map<String, Object?> message,
  Object? from,
  Object? to,
) => {
  'type': 'message',
  'content': {'data': message, 'from': from, 'to': to},
};

/// Request types the panel may send to a device.
const Set<String> interactiveTypes = {
  'debug',
  'refresh',
  'atom-detail',
  'atom-getter',
  'debugger-online',
  'database-pagination',
};

/// Whether [type] is a panel request the device should answer.
bool isInteractiveType(String type) =>
    interactiveTypes.contains(type) ||
    type.startsWith('atom-detail-') ||
    type.startsWith('atom-getter-');
