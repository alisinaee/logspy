import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/widgets.dart';

import '../core/runtime.dart';
import '../platform/last_run_store.dart';

/// What is left of the app's previous run.
@immutable
class LogSpyLastRun {
  /// Creates a summary.
  const LogSpyLastRun({
    required this.startedAt,
    required this.endedAt,
    required this.itemCount,
    required this.endedWithError,
  });

  /// When that run started LOGSPY.
  final DateTime startedAt;

  /// The time of its last kept item.
  final DateTime endedAt;

  /// Console lines, requests and system facts kept from its end.
  final int itemCount;

  /// Whether an error was logged in its last 10 seconds.
  final bool endedWithError;
}

typedef _Item = ({String type, int timestamp, String json});

/// Keeps the end of the current recording on the device, and holds the one the
/// previous run left.
///
/// The text is one JSON value per line: a header, then recording items. A line
/// that cannot be read is dropped.
class LastRunKeeper extends ChangeNotifier {
  /// Creates a keeper. With [keep] false it only removes what was kept.
  LastRunKeeper(this.runtime, this.store, {bool keep = true})
      : _keep = keep,
        _startedAt = DateTime.now();

  /// Most items kept.
  static const int maxItems = 500;

  /// Longest wait for a change to be written.
  static const Duration interval = Duration(seconds: 5);

  /// Wait after an error.
  static const Duration errorDelay = Duration(milliseconds: 200);

  static const String _current = 'current';
  static const String _last = 'last';

  /// The owning runtime.
  final LogSpyRuntime runtime;

  /// Where the text goes.
  final LastRunStore store;

  /// Whether this run is kept. Turning it off deletes what was kept.
  bool get keep => _keep;
  bool _keep;

  set keep(bool value) {
    if (value == _keep) return;
    _keep = value;
    // [start] has not run: it acts on the new value.
    if (_started == null || _disposed) return;
    if (value) return _watch();
    _ready = false;
    _timer?.cancel();
    _timer = null;
    _tail.clear();
    _bytes = _system?.$2 ?? 0;
    _dirty = false;
    _lastRun = null;
    _lastItems = const [];
    _writes = _writes.then((_) async {
      await store.delete(_current);
      await store.delete(_last);
    }).catchError((Object _) {});
    notifyListeners();
  }

  final DateTime _startedAt;
  final ListQueue<(String, int)> _tail = ListQueue();
  // System info: recorded once, at the start, and kept whatever follows.
  (String, int)? _system;
  int _bytes = 0;
  bool _dirty = false;
  bool _ready = false;
  bool _disposed = false;
  Timer? _timer;
  bool _urgent = false;
  Future<void> _writes = Future.value();
  Future<void>? _started;
  AppLifecycleListener? _lifecycle;
  LogSpyLastRun? _lastRun;
  List<_Item> _lastItems = const [];
  bool _sending = false;

  /// The previous run, once [start] has read it.
  LogSpyLastRun? get lastRun => _lastRun;

  /// Reads what the previous run left. Call once the binding exists; writing
  /// waits for it.
  Future<void> start() => _started ??= _start();

  Future<void> _start() async {
    try {
      if (!keep) {
        await store.delete(_current);
        await store.delete(_last);
        return;
      }
      final current = await _read(_current);
      // A run with only device facts is not worth replacing an older one.
      if (current != null && current.$2.any((i) => i.type != 'system')) {
        await store.write(_last, current.$3);
      }
      await store.delete(_current);
      final last = await _read(_last);
      if (last != null && last.$2.isNotEmpty) {
        _lastItems = last.$2;
        _lastRun = _summary(last.$1, last.$2);
        if (!_disposed) notifyListeners();
      } else {
        await store.delete(_last);
      }
    } catch (error) {
      runtime.diagnostics.warn('Could not read the last run: $error');
    }
    if (!_disposed && keep) _watch();
  }

  void _watch() {
    _ready = true;
    if (_dirty) _schedule(urgent: false);
    runtime.safely(() {
      _lifecycle ??= AppLifecycleListener(
        onStateChange: (state) {
          if (state != AppLifecycleState.resumed) unawaited(flush());
        },
      );
    });
  }

  // The start time, the readable items and the text as it was.
  Future<(int, List<_Item>, String)?> _read(String slot) async {
    String? text;
    try {
      text = await store.read(slot);
    } catch (_) {
      await store.delete(slot);
    }
    if (text == null) return null;
    int? startedAt;
    final items = <_Item>[];
    for (final line in text.split('\n')) {
      try {
        final value = jsonDecode(line);
        if (value case {'v': 1, 'startedAt': final int time}) {
          startedAt = time;
        } else if (value
            case {
              'type': final String type,
              'timestamp': final int time,
              'data': final Object data,
            }) {
          items.add((type: type, timestamp: time, json: jsonEncode(data)));
        }
      } catch (_) {}
    }
    final start = startedAt ?? (items.isEmpty ? 0 : items.first.timestamp);
    return (start, items, text);
  }

  LogSpyLastRun _summary(int startedAt, List<_Item> items) {
    final end = items.last.timestamp;
    return LogSpyLastRun(
      startedAt: DateTime.fromMillisecondsSinceEpoch(startedAt),
      endedAt: DateTime.fromMillisecondsSinceEpoch(end),
      itemCount: items.length,
      endedWithError: items.any((i) => end - i.timestamp <= 10000 && _isError(i.type, i.json)),
    );
  }

  static bool _isError(String type, String json) =>
      type == 'console' && json.contains('"logType":"error"');

  /// Adds one recording item. [json] is its encoded data.
  void add(String type, int timestamp, String json) {
    if (!keep || _disposed || json.length > store.maxBytes) return;
    final line = '{"type":${jsonEncode(type)},"timestamp":$timestamp,"data":$json}';
    // One for the line break.
    final size = utf8.encode(line).length + 1;
    final budget = store.maxBytes - 64;
    if (size > budget) return;
    _bytes += size;
    if (type == 'system') {
      _bytes -= _system?.$2 ?? 0;
      _system = (line, size);
    } else {
      _tail.add((line, size));
    }
    final most = _system == null ? maxItems : maxItems - 1;
    while (_tail.length > most || (_bytes > budget && _tail.length > 1)) {
      _bytes -= _tail.removeFirst().$2;
    }
    if (_bytes > budget) {
      // One item that fills all the space.
      _bytes -= _system?.$2 ?? 0;
      _system = null;
    }
    _dirty = true;
    if (_ready) _schedule(urgent: _isError(type, json));
  }

  void _schedule({required bool urgent}) {
    if (_timer != null && (_urgent || !urgent)) return;
    _timer?.cancel();
    _urgent = urgent;
    _timer = Timer(urgent ? errorDelay : interval, () => unawaited(flush()));
  }

  /// Replaces the data of every kept item with what [change] makes of it.
  void rewrite(Object? Function(Object? data) change) {
    (String, int) redo((String, int) line) {
      final item = jsonDecode(line.$1) as Map<String, Object?>;
      item['data'] = change(item['data']);
      final text = jsonEncode(item);
      return (text, utf8.encode(text).length + 1);
    }

    final tail = _tail.map(redo).toList();
    _tail
      ..clear()
      ..addAll(tail);
    final system = _system;
    if (system != null) _system = redo(system);
    _bytes = _tail.fold(_system?.$2 ?? 0, (sum, line) => sum + line.$2);
    _dirty = true;
    if (_ready) _schedule(urgent: true);
  }

  /// Writes now if something changed. Completes when the writes are done.
  Future<void> flush() {
    _timer?.cancel();
    _timer = null;
    if (!_ready || !_dirty) return _writes;
    _dirty = false;
    final text = StringBuffer('{"v":1,"startedAt":${_startedAt.millisecondsSinceEpoch}}\n');
    if (_system case (final line, _)) text.writeln(line);
    for (final line in _tail) {
      text.writeln(line.$1);
    }
    final content = text.toString();
    return _writes = _writes.then((_) => store.write(_current, content)).catchError((Object error) {
      runtime.diagnostics.warn('Could not keep the logs on this device: $error');
    });
  }

  /// Uploads the previous run and then removes it. Returns the item count, or
  /// 0 when there is none. Throws a readable error and keeps it on failure.
  Future<int> upload({required String note, String? title}) async {
    await start();
    final run = _lastRun;
    if (run == null) return 0;
    if (note.trim().isEmpty) throw ArgumentError('Add a note before uploading.');
    if (_sending) throw StateError('The logs of the last run are already being sent.');
    _sending = true;
    try {
      final count = await runtime.recorder.send(
        // Written under the rules of that run; today's count too.
        [
          for (final i in _lastItems)
            (
              type: i.type,
              timestamp: i.timestamp,
              json: jsonEncode(runtime.scrubber.wire(jsonDecode(i.json))),
            ),
        ],
        title: title ?? 'Last run',
        note: note,
        start: run.startedAt,
        end: run.endedAt,
        url: '',
      );
      // A newer one cannot appear while running, so this removes what was sent.
      await discard();
      return count;
    } finally {
      _sending = false;
    }
  }

  /// Removes the previous run.
  Future<void> discard() async {
    await start();
    _lastRun = null;
    _lastItems = const [];
    try {
      await store.delete(_last);
    } catch (_) {}
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _lifecycle?.dispose();
    super.dispose();
  }
}
