/// Helpers for reading, validating, mutating and diffing LOGSPY remote
/// settings against the canonical schema.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'api.dart';
import 'settings_schema.g.dart';

export 'settings_schema.g.dart'
    show
        LogSpySettingGroupMeta,
        LogSpySettingMeta,
        logspySettingGroups,
        logspySettingsCatalog,
        logspySettingsDocsBaseUrl,
        logspySettingsSchemaVersion;

final Map<String, LogSpySettingMeta> _metaByKey = {
  for (final meta in logspySettingsCatalog) meta.key: meta,
};

final Set<String> _groupIds = {for (final g in logspySettingGroups) g.id};

final RegExp _policyName = RegExp(r'^[A-Za-z0-9_.-]{1,64}$');
final RegExp _separators = RegExp('[_-]');
final RegExp _hexColor = RegExp(r'^#[0-9A-Fa-f]{6}$');
final RegExp _timeZoneOffset = RegExp(
  r'^(?:utc)?([+-])(\d{1,2})(?::([0-5]\d))?$',
  caseSensitive: false,
);

/// [raw] in the one form server and devices take: `local`, `utc` or
/// `UTC+03:30`. Also reads `UTC+3`, `+3` and any letter case.
String _timeZone(String key, String raw) {
  final lower = raw.toLowerCase();
  if (lower == 'local' || lower == 'utc') return lower;
  final match = _timeZoneOffset.firstMatch(raw);
  if (match == null || int.parse(match[2]!) > 14) {
    throw LogspyException(
      '"$key" must be local, utc or an offset up to 14 hours such as '
      'UTC+03:30, UTC-5 or +3 (got "$raw").',
    );
  }
  return 'UTC${match[1]}${match[2]!.padLeft(2, '0')}:${match[3] ?? '00'}';
}

/// Returns schema metadata for a dotted [key], or `null` if unknown.
LogSpySettingMeta? lookupSettingMeta(String key) => _metaByKey[key];

/// Returns group metadata for [id], or `null` if unknown.
LogSpySettingGroupMeta? lookupSettingGroup(String id) {
  for (final g in logspySettingGroups) {
    if (g.id == id) return g;
  }
  return null;
}

/// Returns a fresh default value for [meta].
Object? defaultValueForSetting(LogSpySettingMeta meta) => switch (meta.type) {
  'string_list' || 'enum_list' => <String>[],
  'int_map' => <String, int>{},
  'string_map' => <String, String>{},
  _ => null,
};

/// Returns a fresh, mutable nested map of all settings at their defaults.
Map<String, Object?> defaultSettingsMap() {
  final root = <String, Object?>{};
  for (final meta in logspySettingsCatalog) {
    _setPathRaw(root, meta.key, defaultValueForSetting(meta));
  }
  return root;
}

/// Deep copies a JSON-compatible value so mutations never leak to callers.
Object? _deepCopy(Object? value) {
  if (value is Map) {
    return <String, Object?>{
      for (final e in value.entries) '${e.key}': _deepCopy(e.value),
    };
  }
  if (value is List) {
    return [for (final item in value) _deepCopy(item)];
  }
  return value;
}

/// Deep copies a settings map.
Map<String, Object?> deepCopySettings(Map<String, Object?> source) =>
    (_deepCopy(source) as Map).cast<String, Object?>();

/// Normalizes a partial or raw settings map into a full schema-complete map.
Map<String, Object?> normalizeSettingsMap(Map<String, Object?>? raw) {
  final out = defaultSettingsMap();
  if (raw == null) return out;
  for (final meta in logspySettingsCatalog) {
    final value = getSettingPath(raw, meta.key);
    if (value != null) {
      _setPathRaw(out, meta.key, validateSettingValue(meta.key, value));
    }
  }
  return out;
}

/// Reads the value at a dotted [key] from a nested [settings] map.
Object? getSettingPath(Map<String, Object?> settings, String key) {
  Object? current = settings;
  for (final part in key.split('.')) {
    if (current is! Map) return null;
    if (!current.containsKey(part)) return null;
    current = current[part];
  }
  return current;
}

void _setPathRaw(Map<String, Object?> settings, String key, Object? value) {
  final parts = key.split('.');
  var current = settings;
  for (var i = 0; i < parts.length - 1; i++) {
    final part = parts[i];
    final next = current[part];
    if (next is Map<String, Object?>) {
      current = next;
    } else if (next is Map) {
      final copy = next.cast<String, Object?>();
      current[part] = copy;
      current = copy;
    } else {
      final created = <String, Object?>{};
      current[part] = created;
      current = created;
    }
  }
  current[parts.last] = value;
}

/// Parses and validates a CLI string [rawValue] for dotted setting [key].
///
/// Supports `null` or `default` to reset/clear, `true`/`false`, ints/doubles,
/// comma-separated lists, and JSON arrays or objects.
Object? parseSettingAssignment(String key, String rawValue) {
  final meta = lookupSettingMeta(key);
  if (meta == null) {
    throw LogspyException(
      'Unknown setting "$key". Run `logspy settings schema` to list valid '
      'keys.',
    );
  }
  final trimmed = rawValue.trim();
  final lower = trimmed.toLowerCase();
  if (lower == 'null' || lower == 'default') {
    return defaultValueForSetting(meta);
  }
  return switch (meta.type) {
    'nullable_bool' => _parseBool(key, trimmed),
    'nullable_int' => _parseInt(meta, trimmed),
    'nullable_number' => _parseNumber(meta, trimmed),
    'nullable_string' => _validateString(meta, trimmed),
    'nullable_color' => _validateColor(key, trimmed),
    'nullable_enum' => _validateEnum(meta, trimmed),
    'string_list' => _parseStringList(meta, trimmed),
    'enum_list' || 'nullable_enum_list' => _parseEnumList(meta, trimmed),
    'int_map' => _parseIntMap(meta, trimmed),
    'string_map' => _parseStringMap(meta, trimmed),
    _ => throw LogspyException('Unsupported setting type "${meta.type}".'),
  };
}

/// Validates a typed (or string-encoded) [value] for dotted setting [key].
Object? validateSettingValue(String key, Object? value) {
  final meta = lookupSettingMeta(key);
  if (meta == null) {
    throw LogspyException(
      'Unknown setting "$key". Run `logspy settings schema` to list valid '
      'keys.',
    );
  }
  if (value == null) return defaultValueForSetting(meta);
  if (value is String) {
    return parseSettingAssignment(key, value);
  }
  switch (meta.type) {
    case 'nullable_bool':
      if (value is! bool) {
        throw LogspyException('"$key" must be true, false or null.');
      }
      return value;
    case 'nullable_int':
      if (value is! int) {
        if (value is num && value == value.toInt()) {
          return _checkIntRange(meta, value.toInt());
        }
        throw LogspyException('"$key" must be an integer or null.');
      }
      return _checkIntRange(meta, value);
    case 'nullable_number':
      if (value is! num || value.isNaN || value.isInfinite) {
        throw LogspyException('"$key" must be a number or null.');
      }
      return _checkNumRange(meta, value);
    case 'nullable_string':
    case 'nullable_color':
    case 'nullable_enum':
      throw LogspyException('"$key" must be a string or null.');
    case 'string_list':
      if (value is! List) {
        throw LogspyException('"$key" must be a list of strings.');
      }
      return _validateStringList(meta, value);
    case 'enum_list':
    case 'nullable_enum_list':
      if (value is! List) {
        throw LogspyException('"$key" must be a list of strings.');
      }
      return _validateEnumList(meta, value);
    case 'int_map':
      if (value is! Map) {
        throw LogspyException(
          '"$key" must be an object mapping strings to ints.',
        );
      }
      return _validateIntMap(meta, value);
    case 'string_map':
      if (value is! Map) {
        throw LogspyException(
          '"$key" must be an object mapping strings to strings.',
        );
      }
      return _validateStringMap(meta, value);
    default:
      throw LogspyException('Unsupported setting type "${meta.type}".');
  }
}

bool _parseBool(String key, String raw) => switch (raw.toLowerCase()) {
  'true' || '1' || 'yes' || 'on' => true,
  'false' || '0' || 'no' || 'off' => false,
  _ =>
    throw LogspyException('"$key" must be true, false or null (got "$raw").'),
};

int _parseInt(LogSpySettingMeta meta, String raw) {
  final n = int.tryParse(raw);
  if (n == null) {
    throw LogspyException(
      '"${meta.key}" must be an integer or null (got "$raw").',
    );
  }
  return _checkIntRange(meta, n);
}

int _checkIntRange(LogSpySettingMeta meta, int value) {
  if (meta.min != null && value < meta.min!) {
    throw LogspyException('"${meta.key}" must be at least ${meta.min}.');
  }
  if (meta.max != null && value > meta.max!) {
    throw LogspyException('"${meta.key}" must be at most ${meta.max}.');
  }
  return value;
}

num _parseNumber(LogSpySettingMeta meta, String raw) {
  final n = num.tryParse(raw);
  if (n == null || n.isNaN || n.isInfinite) {
    throw LogspyException(
      '"${meta.key}" must be a number or null (got "$raw").',
    );
  }
  return _checkNumRange(meta, n);
}

num _checkNumRange(LogSpySettingMeta meta, num value) {
  if (meta.min != null && value < meta.min!) {
    throw LogspyException('"${meta.key}" must be at least ${meta.min}.');
  }
  if (meta.max != null && value > meta.max!) {
    throw LogspyException('"${meta.key}" must be at most ${meta.max}.');
  }
  return value;
}

String _validateString(LogSpySettingMeta meta, String raw) {
  if (raw.isEmpty) {
    throw LogspyException(
      '"${meta.key}" cannot be empty (use null or default to clear).',
    );
  }
  if (meta.maxLength != null && raw.length > meta.maxLength!) {
    throw LogspyException(
      '"${meta.key}" must be at most ${meta.maxLength} characters.',
    );
  }
  if (meta.key == 'tracking.timeZone') return _timeZone(meta.key, raw);
  return raw;
}

String _validateColor(String key, String raw) {
  if (!_hexColor.hasMatch(raw)) {
    throw LogspyException('"$key" must be a hex color like #2563EB.');
  }
  return raw.toUpperCase();
}

String _validateEnum(LogSpySettingMeta meta, String raw) {
  if (!meta.options.contains(raw)) {
    throw LogspyException(
      '"${meta.key}" must be one of: ${meta.options.join(', ')}.',
    );
  }
  return raw;
}

List<String> _parseStringList(LogSpySettingMeta meta, String raw) {
  if (raw.isEmpty) return <String>[];
  if (raw.startsWith('[')) {
    final decoded = _decodeJson(meta.key, raw);
    if (decoded is! List) {
      throw LogspyException('"${meta.key}" must be a JSON array of strings.');
    }
    return _validateStringList(meta, decoded);
  }
  final parts =
      raw.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
  return _validateStringList(meta, parts);
}

List<String> _validateStringList(LogSpySettingMeta meta, List<Object?> items) {
  final isPolicyIdentifier =
      meta.key == 'privacy.headers' || meta.key == 'privacy.keys';
  final out = <String>[];
  final seen = <String>{};
  for (final item in items) {
    if (item is! String) {
      throw LogspyException('"${meta.key}" entries must be strings.');
    }
    final trimmed = item.trim();
    if (trimmed.isEmpty) continue;
    if (meta.maxLength != null && trimmed.length > meta.maxLength!) {
      throw LogspyException(
        '"${meta.key}" entry "$trimmed" exceeds ${meta.maxLength} characters.',
      );
    }
    if (isPolicyIdentifier) {
      if (!_policyName.hasMatch(trimmed) ||
          trimmed.replaceAll(_separators, '').isEmpty) {
        throw LogspyException(
          '"${meta.key}" entry "$trimmed" must be 1 to 64 letters, digits, '
          '_, . or -.',
        );
      }
      if (seen.add(trimmed.toLowerCase())) out.add(trimmed);
    } else if (seen.add(trimmed)) {
      out.add(trimmed);
    }
  }
  if (meta.maxItems != null && out.length > meta.maxItems!) {
    throw LogspyException(
      '"${meta.key}" allows at most ${meta.maxItems} entries.',
    );
  }
  return out;
}

List<String> _parseEnumList(LogSpySettingMeta meta, String raw) {
  if (raw.isEmpty) return <String>[];
  if (raw.startsWith('[')) {
    final decoded = _decodeJson(meta.key, raw);
    if (decoded is! List) {
      throw LogspyException('"${meta.key}" must be a JSON array of strings.');
    }
    return _validateEnumList(meta, decoded);
  }
  final parts =
      raw.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
  return _validateEnumList(meta, parts);
}

List<String> _validateEnumList(LogSpySettingMeta meta, List<Object?> items) {
  final out = <String>[];
  final seen = <String>{};
  for (final item in items) {
    if (item is! String) {
      throw LogspyException('"${meta.key}" entries must be strings.');
    }
    final trimmed = item.trim();
    if (trimmed.isEmpty) continue;
    if (!meta.options.contains(trimmed)) {
      throw LogspyException(
        '"${meta.key}" has unknown value "$trimmed". Allowed: '
        '${meta.options.join(', ')}.',
      );
    }
    if (seen.add(trimmed)) out.add(trimmed);
  }
  return out;
}

Map<String, int> _parseIntMap(LogSpySettingMeta meta, String raw) {
  if (raw.isEmpty) return <String, int>{};
  if (raw.startsWith('{')) {
    final decoded = _decodeJson(meta.key, raw);
    if (decoded is! Map) {
      throw LogspyException('"${meta.key}" must be a JSON object.');
    }
    return _validateIntMap(meta, decoded);
  }
  final map = <String, Object?>{};
  for (final part in raw.split(',')) {
    final trimmed = part.trim();
    if (trimmed.isEmpty) continue;
    final eq = trimmed.indexOf('=');
    if (eq <= 0) {
      throw LogspyException(
        '"${meta.key}" expects JSON like \'{"/export":65536}\' or '
        'key=int pairs.',
      );
    }
    final k = trimmed.substring(0, eq).trim();
    final v = int.tryParse(trimmed.substring(eq + 1).trim());
    if (v == null) {
      throw LogspyException('"${meta.key}" value for "$k" must be an integer.');
    }
    map[k] = v;
  }
  return _validateIntMap(meta, map);
}

Map<String, int> _validateIntMap(
  LogSpySettingMeta meta,
  Map<Object?, Object?> raw,
) {
  final out = <String, int>{};
  for (final e in raw.entries) {
    final k = '${e.key}'.trim();
    if (k.isEmpty) {
      throw LogspyException('"${meta.key}" cannot have an empty key.');
    }
    final v = e.value;
    final int n;
    if (v is int) {
      n = v;
    } else if (v is num && v == v.toInt()) {
      n = v.toInt();
    } else if (v is String && int.tryParse(v.trim()) != null) {
      n = int.parse(v.trim());
    } else {
      throw LogspyException('"${meta.key}" value for "$k" must be an integer.');
    }
    out[k] = _checkIntRange(meta, n);
  }
  if (meta.maxItems != null && out.length > meta.maxItems!) {
    throw LogspyException(
      '"${meta.key}" allows at most ${meta.maxItems} entries.',
    );
  }
  return out;
}

Map<String, String> _parseStringMap(LogSpySettingMeta meta, String raw) {
  if (raw.isEmpty) return <String, String>{};
  if (raw.startsWith('{')) {
    final decoded = _decodeJson(meta.key, raw);
    if (decoded is! Map) {
      throw LogspyException('"${meta.key}" must be a JSON object.');
    }
    return _validateStringMap(meta, decoded);
  }
  final map = <String, Object?>{};
  for (final part in raw.split(',')) {
    final trimmed = part.trim();
    if (trimmed.isEmpty) continue;
    final eq = trimmed.indexOf('=');
    if (eq <= 0) {
      throw LogspyException(
        '"${meta.key}" expects JSON like \'{"viewLogs":"Inspector"}\' or '
        'key=value pairs.',
      );
    }
    map[trimmed.substring(0, eq).trim()] = trimmed.substring(eq + 1).trim();
  }
  return _validateStringMap(meta, map);
}

Map<String, String> _validateStringMap(
  LogSpySettingMeta meta,
  Map<Object?, Object?> raw,
) {
  final out = <String, String>{};
  for (final e in raw.entries) {
    final k = '${e.key}'.trim();
    if (k.isEmpty) {
      throw LogspyException('"${meta.key}" cannot have an empty key.');
    }
    final v = e.value;
    if (v is! String) {
      throw LogspyException('"${meta.key}" value for "$k" must be a string.');
    }
    if (meta.maxLength != null && v.length > meta.maxLength!) {
      throw LogspyException(
        '"${meta.key}" value for "$k" exceeds ${meta.maxLength} characters.',
      );
    }
    out[k] = v;
  }
  if (meta.maxItems != null && out.length > meta.maxItems!) {
    throw LogspyException(
      '"${meta.key}" allows at most ${meta.maxItems} entries.',
    );
  }
  return out;
}

Object? _decodeJson(String key, String raw) {
  try {
    return jsonDecode(raw);
  } on FormatException catch (e) {
    throw LogspyException('"$key" is not valid JSON: ${e.message}');
  }
}

/// Validates and writes [value] at dotted [key] inside [settings].
///
/// Mutates [settings] in place and returns it.
Map<String, Object?> applySettingPath(
  Map<String, Object?> settings,
  String key,
  Object? value,
) {
  final validated = validateSettingValue(key, value);
  _setPathRaw(settings, key, validated);
  return settings;
}

/// Resets one setting [key], a whole group id, or all settings (when [key] is
/// null or empty) back to schema defaults.
///
/// Mutates [settings] in place and returns it.
Map<String, Object?> resetSettingPath(
  Map<String, Object?> settings,
  String? key,
) {
  // Only the keys of the schema are set, so that others stay.
  if (key == null || key.trim().isEmpty) {
    for (final meta in logspySettingsCatalog) {
      _setPathRaw(settings, meta.key, defaultValueForSetting(meta));
    }
    return settings;
  }
  final target = key.trim();
  if (_groupIds.contains(target)) {
    for (final meta in logspySettingsCatalog) {
      if (meta.group == target) {
        _setPathRaw(settings, meta.key, defaultValueForSetting(meta));
      }
    }
    return settings;
  }
  final meta = lookupSettingMeta(target);
  if (meta == null) {
    throw LogspyException(
      'Unknown setting or group "$target". Run `logspy settings schema` to '
      'list valid keys.',
    );
  }
  _setPathRaw(settings, meta.key, defaultValueForSetting(meta));
  return settings;
}

/// [raw], as the server sent it, with the defaults where it says nothing. Keys
/// this version does not know stay, so that writing it back loses nothing.
Map<String, Object?> keepSettings(Map<Object?, Object?> raw) {
  Map<String, Object?> over(
    Map<String, Object?> base,
    Map<Object?, Object?> top,
  ) {
    for (final e in top.entries) {
      final key = '${e.key}';
      final below = base[key];
      final value = e.value;
      base[key] =
          below is Map<String, Object?> && value is Map
              ? over(below, value)
              : value;
    }
    return base;
  }

  return over(defaultSettingsMap(), deepCopySettings(raw.cast()));
}

/// [raw] with [overrides] set on it, each checked against the schema. Keys this
/// version does not know stay.
Map<String, Object?> patchSettings(
  Map<Object?, Object?> raw,
  Map<String, Object?> overrides,
) {
  final checked = applyOverridesMap(defaultSettingsMap(), overrides);
  final out = keepSettings(raw);
  void walk(String prefix, Map<Object?, Object?> map) {
    for (final e in map.entries) {
      final full = prefix.isEmpty ? '${e.key}' : '$prefix.${e.key}';
      if (lookupSettingMeta(full) != null) {
        _setPathRaw(out, full, getSettingPath(checked, full));
      } else if (e.value is Map) {
        walk(full, e.value! as Map);
      }
    }
  }

  walk('', overrides);
  return out;
}

/// Takes the `reports` group out of what is about to be saved when the server
/// that sent [document] does not have it: servers up to 1.2.0 refuse a group
/// they do not know. Throws when a reports setting would get a value there.
void dropUnsupportedReports(
  Map<String, Object?> document,
  Map<String, Object?> settings,
  Map<String, Object?> projects,
) {
  final stored = document['settings'];
  if (stored is! Map || stored.containsKey('reports')) return;
  for (final scope in [settings, ...projects.values]) {
    if (scope is! Map) continue;
    final reports = scope.remove('reports');
    if (reports is Map && reports.values.any((v) => v != null)) {
      throw LogspyException(
        'This LOGSPY server has no reports settings: it must be newer than '
        '1.2.0. Nothing was saved.',
      );
    }
  }
}

/// What `/settings try` sends for [overrides] (dotted keys or nested groups):
/// only what they set. The device names keys it does not know.
Map<String, Object?> draftSettings(Map<String, Object?> overrides) {
  final out = <String, Object?>{};
  Object? set(Object? value) {
    if (value is Map) {
      final map = {
        for (final e in value.entries)
          if (set(e.value) != null) '${e.key}': set(e.value),
      };
      return map.isEmpty ? null : map;
    }
    if (value is List && value.isEmpty) return null;
    return value;
  }

  for (final e in overrides.entries) {
    final value = set(e.value);
    if (value == null) continue;
    final path = e.key.split('.');
    var node = out;
    for (final part in path.take(path.length - 1)) {
      node =
          node.putIfAbsent(part, () => <String, Object?>{})!
              as Map<String, Object?>;
    }
    final old = node[path.last];
    node[path.last] =
        old is Map<String, Object?> && value is Map<String, Object?>
            ? {...old, ...value}
            : value;
  }
  // The device leaves out any other form of a time zone.
  final tracking = out['tracking'];
  if (tracking is Map && tracking['timeZone'] is String) {
    tracking['timeZone'] = validateSettingValue(
      'tracking.timeZone',
      tracking['timeZone'],
    );
  }
  return out;
}

/// Applies a map of overrides (dotted keys like `privacy.maxBodyBytes` and/or
/// nested group objects) onto a copy of [base].
Map<String, Object?> applyOverridesMap(
  Map<String, Object?> base,
  Map<String, Object?> overrides,
) {
  final next = normalizeSettingsMap(base);
  void walk(String prefix, Map<Object?, Object?> map) {
    for (final e in map.entries) {
      final k = '${e.key}';
      final full = prefix.isEmpty ? k : '$prefix.$k';
      final value = e.value;
      if (lookupSettingMeta(full) != null) {
        applySettingPath(next, full, value);
      } else if (value is Map &&
          logspySettingsCatalog.any((m) => m.key.startsWith('$full.'))) {
        walk(full, value);
      } else {
        // Trigger canonical unknown-setting error.
        applySettingPath(next, full, value);
      }
    }
  }

  walk('', overrides);
  return next;
}

/// Merges a project-level [override] onto [base] global settings, keeping
/// strictest-wins semantics for privacy rules and additive lists.
Map<String, Object?> mergeProjectSettings(
  Map<String, Object?> base,
  Map<String, Object?>? override,
) {
  final out = normalizeSettingsMap(base);
  if (override == null || override.isEmpty) return out;
  for (final meta in logspySettingsCatalog) {
    final ov = getSettingPath(override, meta.key);
    if (ov == null) continue;
    final validated = validateSettingValue(meta.key, ov);
    final current = getSettingPath(out, meta.key);
    switch (meta.key) {
      case 'privacy.headers' || 'privacy.keys':
        final baseList = (current as List?)?.cast<String>() ?? const <String>[];
        final extra = (validated as List).cast<String>();
        final seen = {for (final s in baseList) s.toLowerCase()};
        final merged = [
          ...baseList,
          for (final s in extra)
            if (seen.add(s.toLowerCase())) s,
        ];
        _setPathRaw(out, meta.key, merged);
      case 'privacy.patterns' || 'capture.ignoreUrls':
        final baseList = (current as List?)?.cast<String>() ?? const <String>[];
        final extra = (validated as List).cast<String>();
        final seen = baseList.toSet();
        final merged = [
          ...baseList,
          for (final s in extra)
            if (seen.add(s)) s,
        ];
        _setPathRaw(out, meta.key, merged);
      case 'privacy.maxBodyBytes' || 'privacy.bodyPreviewBytes':
        final a = current as int?;
        final b = validated as int?;
        if (b != null) {
          _setPathRaw(out, meta.key, a == null ? b : math.min(a, b));
        }
      case 'privacy.urlLimits':
        final merged = <String, int>{
          ...?((current as Map?)?.cast<String, int>()),
        };
        for (final e in (validated as Map<String, int>).entries) {
          final existing = merged[e.key];
          merged[e.key] =
              existing == null ? e.value : math.min(existing, e.value);
        }
        _setPathRaw(out, meta.key, merged);
      case 'capture.storage' || 'tracking.remoteControl':
        if (current == false || validated == false) {
          _setPathRaw(out, meta.key, false);
        } else {
          _setPathRaw(out, meta.key, validated);
        }
      case 'strings.overrides' || 'strings.terms':
        final merged = <String, String>{
          ...?((current as Map?)?.cast<String, String>()),
          ...(validated as Map<String, String>),
        };
        _setPathRaw(out, meta.key, merged);
      case 'ui.hiddenMenuItems':
        final extra = (validated as List).cast<String>();
        if (extra.isNotEmpty) {
          _setPathRaw(out, meta.key, extra);
        }
      default:
        _setPathRaw(out, meta.key, validated);
    }
  }
  return out;
}

/// One changed setting between two settings maps.
class SettingDiffEntry {
  /// Creates a diff entry.
  const SettingDiffEntry({
    required this.key,
    required this.before,
    required this.after,
  });

  /// Dotted setting key.
  final String key;

  /// Previous value.
  final Object? before;

  /// New value.
  final Object? after;

  /// Stable JSON representation.
  Map<String, Object?> toJson() => {
    'key': key,
    'before': before,
    'after': after,
  };
}

/// Deep equality for JSON-compatible setting values.
bool settingValuesEqual(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!settingValuesEqual(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final e in a.entries) {
      if (!b.containsKey(e.key) || !settingValuesEqual(e.value, b[e.key])) {
        return false;
      }
    }
    return true;
  }
  return a == b;
}

/// Computes the ordered list of settings that differ between [before] and
/// [after].
List<SettingDiffEntry> diffSettings(
  Map<String, Object?> before,
  Map<String, Object?> after,
) {
  final left = normalizeSettingsMap(before);
  final right = normalizeSettingsMap(after);
  final changes = <SettingDiffEntry>[];
  for (final meta in logspySettingsCatalog) {
    final a = getSettingPath(left, meta.key);
    final b = getSettingPath(right, meta.key);
    if (!settingValuesEqual(a, b)) {
      changes.add(SettingDiffEntry(key: meta.key, before: a, after: b));
    }
  }
  return changes;
}

/// Flattens a nested [settings] map into dotted keys in canonical schema order.
/// When [onlyNonDefault] is true, keys matching schema defaults are omitted.
Map<String, Object?> flattenSettings(
  Map<String, Object?> settings, {
  bool onlyNonDefault = false,
}) {
  final norm = normalizeSettingsMap(settings);
  final out = <String, Object?>{};
  for (final meta in logspySettingsCatalog) {
    final value = getSettingPath(norm, meta.key);
    if (onlyNonDefault &&
        settingValuesEqual(value, defaultValueForSetting(meta))) {
      continue;
    }
    out[meta.key] = value;
  }
  return out;
}

/// Formats any setting value as a concise human-readable string.
String formatSettingValue(Object? value) {
  if (value == null) return 'null (app default)';
  if (value is List) {
    return value.isEmpty ? '[]' : value.join(', ');
  }
  if (value is Map) {
    return value.isEmpty ? '{}' : jsonEncode(value);
  }
  return '$value';
}
