import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'api.dart';
import 'format.dart';

/// Most bytes one compressed recording item may expand to.
const int maxDecodedItemBytes = 16 * 1024 * 1024;

class _DecompressionLimitExceeded implements Exception {
  const _DecompressionLimitExceeded();
}

class _BoundedByteSink implements Sink<List<int>> {
  _BoundedByteSink(this.builder, this.maxBytes);

  final BytesBuilder builder;
  final int maxBytes;
  int _total = 0;

  @override
  void add(List<int> data) {
    _total += data.length;
    if (_total > maxBytes) throw const _DecompressionLimitExceeded();
    builder.add(data);
  }

  @override
  void close() {}
}

List<int> _zlibDecodeBounded(List<int> bytes, int maxBytes) {
  final builder = BytesBuilder(copy: false);
  final sink = _BoundedByteSink(builder, maxBytes);
  final input = ZLibDecoder().startChunkedConversion(sink);
  input.add(bytes);
  input.close();
  return builder.takeBytes();
}

/// One item of a recording file with its `data` decoded.
class RecordingItem {
  RecordingItem(this.type, this.timestamp, this.data);
  final String type;
  final int timestamp;
  final Map<String, Object?>? data;
}

/// `data` is a plain object or a zlib-compressed latin-1 string of JSON.
Map<String, Object?>? decodeItemData(
  Object? data, {
  int maxBytes = maxDecodedItemBytes,
}) {
  if (data is Map) return data.cast<String, Object?>();
  if (data is! String) return null;
  try {
    final bytes = [for (final c in data.codeUnits) c & 255];
    final decoded = _zlibDecodeBounded(bytes, maxBytes);
    final json = jsonDecode(utf8.decode(decoded));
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

/// A decoded recording: console and network sorted the way they happened.
class Recording {
  Recording._(this.fileId, this.meta, this.console, this.requests, this.broken);

  /// Decodes the downloaded JSON of one recording.
  factory Recording.parse(String fileId, Object? raw) {
    final items = decodeRecording(raw);
    Map<String, Object?>? meta;
    final console = <Map<String, Object?>>[];
    final byId = <String, Map<String, Object?>>{};
    var broken = 0;
    for (final i in items) {
      final data = i.data;
      if (i.type == 'meta') {
        meta = data ?? meta;
      } else if (data == null) {
        broken++;
      } else if (i.type == 'console') {
        console.add({if (data['time'] == null) 'time': i.timestamp, ...data});
      } else if (i.type == 'network') {
        byId['${data['id']}'] = data;
      }
    }
    final requests =
        byId.values.toList()..sort(
          (a, b) => (toInt(a['startTime']) ?? 0).compareTo(
            toInt(b['startTime']) ?? 0,
          ),
        );
    return Recording._(fileId, meta, console, requests, broken);
  }

  /// The id on the server.
  final String fileId;

  /// Title, note, device and times, when the file has them. `logTitle` is the
  /// title of the recording and `title` that of the app.
  final Map<String, Object?>? meta;

  /// What [meta] says, as `(label, value)` for people to read.
  List<(String, String)> get facts {
    String text(String key) => '${meta?[key] ?? ''}'.trim();
    final title = text('logTitle');
    return [
      ('title', title.isEmpty ? text('title') : title),
      ('app', title.isEmpty ? '' : text('title')),
      for (final key in ['remark', 'url', 'ua']) (key, text(key)),
    ].where((f) => f.$2.isNotEmpty).toList();
  }

  /// Console lines.
  final List<Map<String, Object?>> console;

  /// Requests, latest state of each, oldest start first.
  final List<Map<String, Object?>> requests;

  /// Items that could not be decoded.
  final int broken;
}

/// One entry of the server's recording list.
class LogspyRecording {
  /// Creates an entry.
  LogspyRecording({
    required this.fileId,
    this.title = '',
    this.app = '',
    this.note = '',
    this.device = '',
    this.createdAt,
    this.size,
  });

  /// Parses one entry of `GET /log/list`.
  factory LogspyRecording.fromLog(Map<String, Object?> log) {
    final tags = log['tags'];
    String tag(List<String> keys) {
      if (tags is List) {
        for (final k in keys) {
          for (final t in tags) {
            if (t is Map && t['key'] == k && '${t['value']}'.isNotEmpty) {
              return '${t['value']}';
            }
          }
        }
      }
      return '';
    }

    final title = tag(['logTitle', 'title']);
    return LogspyRecording(
      fileId: '${log['fileId'] ?? ''}',
      title: title.isEmpty ? '${log['name'] ?? ''}' : title,
      app: tag(['title']),
      note: tag(['remark']),
      device: tag(['name', 'device', 'ua', 'userAgent']),
      createdAt: log['createdAt'] as String?,
      size: toInt(log['size']),
    );
  }

  /// The id to download it with.
  final String fileId;

  /// The title it was saved with, or that of the app when it has none.
  final String title;

  /// The title of the app it comes from.
  final String app;

  /// The note written when saving.
  final String note;

  /// The device that made it.
  final String device;

  /// Upload time, as the server writes it.
  final String? createdAt;

  /// Size in bytes.
  final int? size;

  /// Stable JSON form.
  Map<String, Object?> toJson() => {
    'fileId': fileId,
    'title': title,
    'app': app,
    'note': note,
    'device': device,
    'createdAt': createdAt,
    'size': size,
  };
}
