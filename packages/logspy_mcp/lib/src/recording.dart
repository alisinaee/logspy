import 'dart:convert';
import 'dart:io';

import 'api.dart';

/// One item of a recording file with its `data` decoded.
class RecordingItem {
  RecordingItem(this.type, this.timestamp, this.data);
  final String type;
  final int timestamp;
  final Map<String, Object?>? data;
}

/// `data` is a plain object or a zlib-compressed latin-1 string of JSON.
Map<String, Object?>? decodeItemData(Object? data) {
  if (data is Map) return data.cast<String, Object?>();
  if (data is! String) return null;
  try {
    final bytes = [for (final c in data.codeUnits) c & 255];
    final json = jsonDecode(utf8.decode(zlib.decode(bytes)));
    return json is Map ? json.cast<String, Object?>() : null;
  } catch (_) {
    return null;
  }
}

List<RecordingItem> decodeRecording(Object? raw) {
  if (raw is! List) {
    throw LogspyException('That file is not a recording (expected a list).');
  }
  return [
    for (final item in raw)
      if (item is Map)
        RecordingItem(
          '${item['type'] ?? ''}',
          (item['timestamp'] as num?)?.toInt() ?? 0,
          decodeItemData(item['data']),
        ),
  ];
}
