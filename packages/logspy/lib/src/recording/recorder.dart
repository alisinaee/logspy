import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/runtime.dart';
import '../platform/platform.dart' as platform;

/// Keeps console, network, storage and system messages for a manual
/// recording, and uploads them to the server's recordings API with a note.
///
/// Items use the shape the PageSpy DataHarbor plugin stores, so the panel's
/// recording viewer reads them unchanged.
class LogSpyRecorder extends ChangeNotifier {
  /// Creates a recorder for [runtime].
  LogSpyRecorder(this.runtime);

  /// Most items kept.
  static const int maxItems = 5000;

  /// Most characters kept across items.
  static const int maxChars = 40000000;

  /// The owning runtime.
  final LogSpyRuntime runtime;

  final ListQueue<_Item> _items = ListQueue();
  int _chars = 0;
  DateTime _since = DateTime.now();

  /// Items waiting for upload.
  int get length => _items.length;

  /// Whether there is anything besides system info to upload.
  bool get hasUploadable => _items.any((i) => i.type != 'system');

  /// When the current recording started.
  DateTime get since => _since;

  /// Adds one message payload.
  void add(String type, Object? data) {
    try {
      final json = jsonEncode(data, toEncodable: (v) => v.toString());
      _items.add(_Item(type, DateTime.now().millisecondsSinceEpoch, json));
      _chars += json.length;
      while (_items.length > maxItems || (_chars > maxChars && _items.length > 1)) {
        _chars -= _items.removeFirst().json.length;
      }
      notifyListeners();
    } catch (_) {}
  }

  /// Forgets everything and starts a new recording.
  void clear() {
    _items.clear();
    _chars = 0;
    _since = DateTime.now();
    notifyListeners();
  }

  /// Uploads the recording with a [title] and a required [note]. Throws a
  /// readable message on failure and keeps the buffer.
  Future<int> upload({required String title, required String note}) async {
    if (note.trim().isEmpty) throw ArgumentError('Add a note before uploading.');
    if (!hasUploadable) throw StateError('Nothing to upload yet.');
    final end = DateTime.now();
    final items = <Map<String, Object?>>[
      for (final item in _items)
        {'type': item.type, 'timestamp': item.timestamp, 'data': _pack(item.json)},
    ];
    final deviceName = buildDeviceName(runtime.system);
    items.add({
      'type': 'meta',
      'timestamp': end.millisecondsSinceEpoch,
      'data': _pack(jsonEncode({
        'ua': deviceName,
        'title': runtime.config.title ?? '',
        'url': runtime.currentRoute,
        'startTime': _since.millisecondsSinceEpoch,
        'endTime': end.millisecondsSinceEpoch,
        'logTitle': title,
        'remark': note,
      })),
    });
    final uri = runtime.endpoints.uploadLog({
      'project': runtime.config.project,
      'title': runtime.config.title ?? '',
      'deviceId': runtime.socket.room?.address ?? '',
      'userAgent': deviceName,
      'logTitle': title,
      'remark': note,
    });
    final request = http.MultipartRequest('POST', uri)
      ..files.add(http.MultipartFile.fromString(
        'log',
        jsonEncode(items),
        filename: '${end.millisecondsSinceEpoch}.json',
      ));
    final client = http.Client();
    try {
      final response = await http.Response.fromStream(
        await client.send(request).timeout(const Duration(seconds: 60)),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw StateError('Upload failed: HTTP ${response.statusCode}');
      }
      final body = jsonDecode(response.body);
      if (body is Map && body['success'] == false) {
        throw StateError('Upload failed: ${body['message'] ?? 'server said no'}');
      }
      return items.length - 1;
    } finally {
      client.close();
    }
  }

  // Like DataHarbor: zlib bytes as a latin-1 string where zlib is available,
  // the plain object elsewhere. The panel reads both.
  static Object? _pack(String json) {
    final deflated = platform.zlibDeflate(utf8.encode(json));
    if (deflated == null) return jsonDecode(json);
    return String.fromCharCodes(deflated);
  }
}

class _Item {
  _Item(this.type, this.timestamp, this.json);
  final String type;
  final int timestamp;
  final String json;
}
