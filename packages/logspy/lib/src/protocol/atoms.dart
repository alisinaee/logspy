import 'dart:collection';

import '../core/ids.dart';
import '../format/text.dart';

/// Turns Dart values into the panel's console "atoms".
///
/// Primitives are sent as they are. Maps, lists and other objects are sent as
/// a short preview with an id; the panel asks for their children
/// (`atom-detail`) only when someone expands them, so large objects cost
/// nothing until opened.
class AtomEncoder {
  /// Creates an encoder that keeps at most [capacity] expandable values.
  AtomEncoder({this.capacity = 5000});

  /// How many expandable values are kept for `atom-detail`.
  final int capacity;

  final LinkedHashMap<String, Object?> _values = LinkedHashMap();

  /// The atom for [value].
  Map<String, Object?> encode(Object? value) {
    final id = randomId();
    if (value == null) return {'id': id, 'type': 'null', 'value': null};
    if (value is bool) return {'id': id, 'type': 'boolean', 'value': value};
    if (value is num) {
      if (value is double && (value.isNaN || value.isInfinite)) {
        return {'id': id, 'type': 'number', 'value': value.toString()};
      }
      return {'id': id, 'type': 'number', 'value': value};
    }
    if (value is BigInt) return {'id': id, 'type': 'bigint', 'value': '${value}n'};
    if (value is String) return {'id': id, 'type': 'string', 'value': value};
    if (value is Enum) return {'id': id, 'type': 'string', 'value': value.toString()};
    if (value is Error || value is Exception) {
      final stack = value is Error ? value.stackTrace : null;
      return {
        'id': id,
        'type': 'error',
        'value': stack == null ? safeToString(value) : '${safeToString(value)}\n$stack',
      };
    }
    if (value is StackTrace) return {'id': id, 'type': 'string', 'value': value.toString()};
    if (value is Map || value is Iterable || _hasJson(value)) {
      _remember(id, value);
      return {'id': id, 'type': 'atom', '__atomId': id, 'value': preview(value)};
    }
    return {'id': id, 'type': 'string', 'value': safeToString(value)};
  }

  /// The children of the value behind [atomId], or an empty map when it has
  /// been forgotten.
  Map<String, Object?> detail(String atomId) {
    if (!_values.containsKey(atomId)) return const {};
    final value = _values[atomId];
    final out = <String, Object?>{};
    if (value is Map) {
      var count = 0;
      for (final entry in value.entries) {
        if (++count > 500) {
          out['…'] = encode('${value.length - 500} more');
          break;
        }
        out[safeToString(entry.key)] = encode(entry.value);
      }
      return out;
    }
    if (value is Iterable) {
      var i = 0;
      for (final item in value) {
        if (i >= 500) {
          out['…'] = encode('more items');
          break;
        }
        out['$i'] = encode(item);
        i++;
      }
      out['length'] = encode(value is List ? value.length : i);
      return out;
    }
    final json = _toJson(value);
    if (json is Map) {
      for (final entry in json.entries) {
        out[safeToString(entry.key)] = encode(entry.value);
      }
    } else {
      out['value'] = encode(json ?? safeToString(value));
    }
    out['runtimeType'] = encode(value.runtimeType.toString());
    return out;
  }

  void _remember(String id, Object? value) {
    _values[id] = value;
    while (_values.length > capacity) {
      _values.remove(_values.keys.first);
    }
  }

  /// A one-line preview such as `{a: 1, b: "x", …}` or `[1, 2, …]`.
  static String preview(Object? value, {int max = 80}) {
    String clip(String s) => s.length > max ? '${cutText(s, max - 1)}…' : s;
    String short(Object? v) {
      if (v is String) return '"${v.length > 24 ? '${cutText(v, 23)}…' : v}"';
      if (v is Map) return '{…}';
      if (v is Iterable) return '[…]';
      if (v == null || v is num || v is bool) return '$v';
      return v.runtimeType.toString();
    }

    if (value is Map) {
      final parts = value.entries.take(5).map((e) => '${safeToString(e.key)}: ${short(e.value)}');
      return clip('{${parts.join(', ')}${value.length > 5 ? ', …' : ''}}');
    }
    if (value is List) {
      final parts = value.take(8).map(short);
      return clip('(${value.length}) [${parts.join(', ')}${value.length > 8 ? ', …' : ''}]');
    }
    if (value is Iterable) {
      return clip('${value.runtimeType} {${value.take(8).map(short).join(', ')}}');
    }
    return clip('${value.runtimeType} {…}');
  }

  static bool _hasJson(Object value) {
    try {
      // ignore: avoid_dynamic_calls
      (value as dynamic).toJson;
      return true;
    } catch (_) {
      return false;
    }
  }

  static Object? _toJson(Object? value) {
    try {
      // ignore: avoid_dynamic_calls
      return (value as dynamic).toJson();
    } catch (_) {
      return null;
    }
  }
}

/// `toString()` that never throws.
String safeToString(Object? value) {
  try {
    return value.toString();
  } catch (_) {
    return '<${value.runtimeType}>';
  }
}
