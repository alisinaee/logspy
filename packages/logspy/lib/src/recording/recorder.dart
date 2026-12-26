import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/runtime.dart';
import '../platform/platform.dart' as platform;

/// Keeps console, network, storage and system messages for a manual
/// recording, and uploads them to the server's recordings API with a note.
///
/// Items use the panel's recording format, so the panel's recording viewer
/// reads them unchanged.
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

  /// Told about every item added, with its encoded data.
  void Function(String type, int timestamp, String json)? onItem;

  /// Whether a recording is running. The buffer fills either way; a recording
  /// marks where it starts and ends.
  final ValueNotifier<bool> recording = ValueNotifier(false);

  DateTime? _startedAt;
  int _round = 0;
  bool _saving = false;
  bool _notifying = false;

  /// When the running recording started, or null.
  DateTime? get startedAt => _startedAt;

  /// Whether the recording is being uploaded.
  bool get isSaving => _saving;

  /// Starts a recording: empties the buffer except system info.
  void start() {
    _round++;
    _items.removeWhere((i) => i.type != 'system');
    _chars = _items.fold(0, (sum, i) => sum + i.json.length);
    _since = _startedAt = DateTime.now();
    recording.value = true;
    runtime.changed();
    _changed();
  }

  /// Ends the recording without uploading. The items stay.
  void stop() {
    if (_startedAt == null) return;
    _startedAt = null;
    recording.value = false;
    runtime.changed();
    _changed();
  }

  /// Uploads with a [note] and ends the recording. See [upload].
  Future<int> save({required String note, String? title}) {
    final name = title?.trim() ?? '';
    return upload(title: name.isEmpty ? _defaultTitle(DateTime.now()) : name, note: note);
  }

  String _defaultTitle(DateTime now) {
    final d = runtime.timeZone.convert(now);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${runtime.look.strings.recordingTitle} ${two(d.hour)}:${two(d.minute)}';
  }

  /// Items waiting for upload.
  int get length => _items.length;

  /// Whether there is anything besides system info to upload.
  bool get hasUploadable => _items.any((i) => i.type != 'system');

  /// When the current recording started.
  DateTime get since => _since;

  /// Adds one message payload.
  ///
  /// [time] is when it happened, when that was not just now.
  void add(String type, Object? data, {DateTime? time}) {
    try {
      final json = jsonEncode(data, toEncodable: (v) => v.toString());
      final timestamp = (time ?? DateTime.now()).millisecondsSinceEpoch;
      onItem?.call(type, timestamp, json);
      if (type == 'system') {
        // Newer facts replace the older ones.
        _items.removeWhere((i) => i.type == 'system');
        _items.addFirst(_Item(type, timestamp, json));
        _chars = _items.fold(0, (sum, i) => sum + i.json.length);
      } else {
        _items.add(_Item(type, timestamp, json));
        _chars += json.length;
      }
      _trim();
      _changed();
    } catch (_) {}
  }

  // The oldest go first, but system info stays: later recordings need it too.
  // The newest item always stays.
  void _trim() {
    while (_items.length > maxItems || _chars > maxChars) {
      final oldest = _items.firstWhere((i) => i.type != 'system', orElse: () => _items.first);
      if (identical(oldest, _items.last)) return;
      _items.remove(oldest);
      _chars -= oldest.json.length;
    }
  }

  /// Replaces the data of every kept item with what [change] makes of it.
  void rewrite(Object? Function(Object? data) change) {
    final kept = [
      for (final i in _items) _Item(i.type, i.timestamp, jsonEncode(change(jsonDecode(i.json)))),
    ];
    _items
      ..clear()
      ..addAll(kept);
    _chars = _items.fold(0, (sum, i) => sum + i.json.length);
  }

  /// Forgets everything and starts a new recording.
  void clear() {
    _items.clear();
    _chars = 0;
    _since = DateTime.now();
    _changed();
  }

  // Later in the same tick, once. A line can be logged while widgets build,
  // and marking the open LOGSPY sheet for a rebuild then is an error. That
  // error is logged too, so telling it at once would never end.
  void _changed() {
    if (_notifying || !hasListeners) return;
    _notifying = true;
    scheduleMicrotask(() {
      _notifying = false;
      notifyListeners();
    });
  }

  /// Uploads the recording with a [title] and a required [note]. On success
  /// the uploaded items are removed (system info stays for later recordings)
  /// and items added during the upload are kept, and a running recording
  /// ends. Throws a readable message on failure and keeps the buffer. A second
  /// upload is refused until the first one ends.
  Future<int> upload({required String title, required String note}) async {
    if (_saving) throw StateError('The recording is already being saved.');
    if (note.trim().isEmpty) throw ArgumentError('Add a note before uploading.');
    if (!hasUploadable) throw StateError('Nothing to upload yet.');
    _saving = true;
    try {
      return await _upload(title, note);
    } finally {
      _saving = false;
    }
  }

  Future<int> _upload(String title, String note) async {
    final round = _round;
    final end = DateTime.now();
    runtime.recordSystem();
    final snapshot = _items.toList();
    final count = await send(
      [for (final i in snapshot) (type: i.type, timestamp: i.timestamp, json: i.json)],
      title: title,
      note: note,
      start: _since,
      end: end,
      // A page opened during the app's pause stays on the device.
      url: runtime.paused ? '' : runtime.currentRoute,
    );
    // A recording started during the upload keeps its own start and goes on.
    final same = round == _round;
    _removeUploaded(snapshot, same ? end : _since);
    if (same) stop();
    return count;
  }

  /// Sends [source] as one recording and returns how many items it had.
  /// Leaves the buffer alone.
  Future<int> send(
    Iterable<({String type, int timestamp, String json})> source, {
    required String title,
    required String note,
    required DateTime start,
    required DateTime end,
    required String url,
  }) async {
    if (!runtime.endpoints.hasServer) {
      throw StateError('There is no server to upload to. Set LOGSPY_SERVER=host:port.');
    }
    title = runtime.scrubber.text(title);
    note = runtime.scrubber.text(note);
    final items = <Map<String, Object?>>[
      for (final item in source)
        {'type': item.type, 'timestamp': item.timestamp, 'data': _pack(item.json)},
    ];
    final deviceName = buildDeviceName(runtime.system);
    // As in the device list: the app name when the config has no title.
    final app = runtime.socket.title;
    items.add({
      'type': 'meta',
      'timestamp': end.millisecondsSinceEpoch,
      'data': _pack(jsonEncode({
        'ua': deviceName,
        'title': app,
        'url': url,
        'startTime': start.millisecondsSinceEpoch,
        'endTime': end.millisecondsSinceEpoch,
        'logTitle': title,
        'remark': note,
      })),
    });
    final uri = runtime.endpoints.uploadLog({
      'project': runtime.config.project,
      'title': app,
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
    Future<http.Response> exchange() async => http.Response.fromStream(await client.send(request));
    try {
      // Reading the answer counts too, or a server that stalls in the middle
      // of it would hold the recording for good.
      final response = await exchange().timeout(
        const Duration(seconds: 60),
        onTimeout: () => throw TimeoutException('The upload did not finish in 60 seconds.'),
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

  void _removeUploaded(List<_Item> snapshot, DateTime end) {
    final uploaded = Set<_Item>.identity()..addAll(snapshot.where((i) => i.type != 'system'));
    _items.removeWhere(uploaded.contains);
    _chars = _items.fold(0, (sum, i) => sum + i.json.length);
    _since = end;
    _changed();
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
