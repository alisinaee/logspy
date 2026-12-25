import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/config.dart';
import 'entries.dart';

/// On-device settings, changed from the LOGSPY settings sheet and kept
/// between launches.
@immutable
class LogSpySettings {
  /// Creates settings.
  const LogSpySettings({
    this.keepLogs = true,
    this.levels = const {
      LogSpyLevel.debug,
      LogSpyLevel.log,
      LogSpyLevel.info,
      LogSpyLevel.warn,
      LogSpyLevel.error,
    },
    this.networkKinds = const {
      LogSpyNetworkKind.api,
      LogSpyNetworkKind.image,
      LogSpyNetworkKind.media,
      LogSpyNetworkKind.other,
    },
    this.mutedTags = const {},
  });

  /// Keep logs on the device for the viewer and recordings. The panel still
  /// gets everything while connected.
  final bool keepLogs;

  /// Console levels kept on the device.
  final Set<LogSpyLevel> levels;

  /// Request kinds kept on the device.
  final Set<LogSpyNetworkKind> networkKinds;

  /// Tags whose lines are not kept on the device.
  final Set<String> mutedTags;

  /// A copy with some fields replaced.
  LogSpySettings copyWith({
    bool? keepLogs,
    Set<LogSpyLevel>? levels,
    Set<LogSpyNetworkKind>? networkKinds,
    Set<String>? mutedTags,
  }) =>
      LogSpySettings(
        keepLogs: keepLogs ?? this.keepLogs,
        levels: levels ?? this.levels,
        networkKinds: networkKinds ?? this.networkKinds,
        mutedTags: mutedTags ?? this.mutedTags,
      );

  Map<String, Object?> _toJson() => {
        'keepLogs': keepLogs,
        'levels': [for (final l in levels) l.name],
        'networkKinds': [for (final k in networkKinds) k.name],
        'mutedTags': mutedTags.toList(),
      };

  static LogSpySettings _fromJson(Object? json) {
    if (json is! Map) return const LogSpySettings();
    Set<T> pick<T extends Enum>(Object? list, List<T> values, Set<T> fallback) {
      if (list is! List) return fallback;
      final names = list.whereType<String>().toSet();
      return {
        for (final v in values)
          if (names.contains(v.name)) v
      };
    }

    const d = LogSpySettings();
    return LogSpySettings(
      keepLogs: json['keepLogs'] != false,
      levels: pick(json['levels'], LogSpyLevel.values, d.levels),
      networkKinds: pick(json['networkKinds'], LogSpyNetworkKind.values, d.networkKinds),
      mutedTags: json['mutedTags'] is List
          ? (json['mutedTags'] as List).whereType<String>().toSet()
          : const {},
    );
  }
}

/// Saved copy of a [LogSpyStore]'s entries, so a clear can be undone.
class LogSpyStoreSnapshot {
  LogSpyStoreSnapshot._({
    required this.logs,
    required this.errors,
    required this.requests,
    required this.routes,
    required this.unseenErrors,
  });

  /// Console lines in order, oldest first.
  final List<LogSpyLogEntry> logs;

  /// Errors in order, oldest first.
  final List<LogSpyLogEntry> errors;

  /// Requests in order, oldest first.
  final List<LogSpyNetworkEntry> requests;

  /// Navigation steps in order, oldest first.
  final List<LogSpyRouteEntry> routes;

  /// Unseen error count at snapshot time.
  final int unseenErrors;

  bool _restored = false;
}

/// Everything the on-device viewer shows. Lists are capped; the oldest
/// entries drop first. Listeners are notified at most every 150 ms.
class LogSpyStore extends ChangeNotifier {
  /// Most console lines kept.
  static const int maxLogs = 2000;

  /// Most errors kept separately from ordinary console lines.
  static const int maxErrors = 500;

  /// Most requests kept.
  static const int maxRequests = 1000;

  // Approximate, in characters of request and response bodies kept.
  static const int _bodyBudget = 24 * 1024 * 1024;

  /// Most route steps kept.
  static const int maxRoutes = 500;

  static const String _settingsKey = 'logspy.settings.v1';

  final ListQueue<LogSpyLogEntry> _logs = ListQueue();
  final ListQueue<LogSpyLogEntry> _errors = ListQueue();
  final ListQueue<LogSpyNetworkEntry> _requests = ListQueue();
  final Map<String, LogSpyNetworkEntry> _requestsById = {};
  // Body size last counted for each request, and their sum.
  final Map<String, int> _bodySizes = {};
  int _bodyTotal = 0;
  final ListQueue<LogSpyRouteEntry> _routes = ListQueue();
  LogSpySettings _settings = const LogSpySettings();
  int _unseenErrors = 0;
  Timer? _notifyTimer;
  bool _disposed = false;

  /// Console lines, oldest first.
  List<LogSpyLogEntry> get logs => List.unmodifiable(_logs);

  /// Errors only, oldest first. Kept in their own buffer so ordinary console
  /// lines cannot push them out.
  List<LogSpyLogEntry> get errors => List.unmodifiable(_errors);

  /// Errors added since the Errors tab was last opened.
  int get unseenErrorCount => math.min(_unseenErrors, _errors.length);

  /// Marks all current errors as seen.
  void markErrorsSeen() {
    if (_unseenErrors == 0) return;
    _unseenErrors = 0;
    _schedule(now: true);
  }

  /// Requests, oldest first.
  List<LogSpyNetworkEntry> get requests => List.unmodifiable(_requests);

  /// Navigation steps, oldest first.
  List<LogSpyRouteEntry> get routes => List.unmodifiable(_routes);

  /// Current settings.
  LogSpySettings get settings => _settings;

  /// Loads settings saved on the device. Fails quietly.
  Future<void> loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_settingsKey);
      if (raw != null) _settings = LogSpySettings._fromJson(jsonDecode(raw));
      _schedule();
    } catch (_) {}
  }

  /// Changes and saves settings.
  Future<void> updateSettings(LogSpySettings settings) async {
    _settings = settings;
    _schedule();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_settingsKey, jsonEncode(settings._toJson()));
    } catch (_) {}
  }

  /// Whether [entry] passes the device settings.
  bool keeps(LogSpyLogEntry entry) =>
      _settings.keepLogs &&
      _settings.levels.contains(entry.level) &&
      (entry.tag == null || !_settings.mutedTags.contains(entry.tag));

  /// Adds a console line if the settings allow it.
  void addLog(LogSpyLogEntry entry) {
    if (!keeps(entry)) return;
    _logs.add(entry);
    if (entry.isError) {
      _errors.add(entry);
      while (_errors.length > maxErrors) {
        _errors.removeFirst();
      }
      _unseenErrors = math.min(_unseenErrors + 1, _errors.length);
    }
    while (_logs.length > maxLogs) {
      _logs.removeFirst();
    }
    _schedule();
  }

  /// Adds or updates a request.
  void upsertRequest(LogSpyNetworkEntry entry) {
    if (!_settings.keepLogs) return;
    if (!_requestsById.containsKey(entry.id)) {
      _requestsById[entry.id] = entry;
      _requests.add(entry);
      while (_requests.length > maxRequests) {
        _forget(_requests.removeFirst().id);
      }
    }
    _countBodies(entry);
    _schedule();
  }

  void _forget(String id) {
    _requestsById.remove(id);
    _bodyTotal -= _bodySizes.remove(id) ?? 0;
  }

  // Bodies arrive after the entry, so every update recounts it. Over budget,
  // the oldest requests that hold a body go; the newest request stays.
  void _countBodies(LogSpyNetworkEntry entry) {
    // Already evicted by the count cap.
    if (!_requestsById.containsKey(entry.id)) return;
    final size = entry.bodySize;
    _bodyTotal += size - (_bodySizes[entry.id] ?? 0);
    _bodySizes[entry.id] = size;
    if (_bodyTotal <= _bodyBudget) return;
    var excess = _bodyTotal - _bodyBudget;
    final newest = _requests.last;
    final drop = <LogSpyNetworkEntry>{};
    for (final old in _requests) {
      if (excess <= 0 || identical(old, newest)) break;
      final held = _bodySizes[old.id] ?? 0;
      if (held == 0) continue;
      drop.add(old);
      excess -= held;
    }
    _requests.removeWhere(drop.contains);
    for (final old in drop) {
      _forget(old.id);
    }
  }

  /// Hides requests whose kind the settings exclude.
  bool showsRequest(LogSpyNetworkEntry entry) =>
      !entry.isDone || _settings.networkKinds.contains(entry.kind);

  /// Adds a navigation step.
  void addRoute(LogSpyRouteEntry entry) {
    if (!_settings.keepLogs) return;
    _routes.add(entry);
    while (_routes.length > maxRoutes) {
      _routes.removeFirst();
    }
    _schedule();
  }

  /// Empties every list.
  void clear() {
    _logs.clear();
    _errors.clear();
    _requests.clear();
    _requestsById.clear();
    _bodySizes.clear();
    _bodyTotal = 0;
    _routes.clear();
    _unseenErrors = 0;
    _schedule(now: true);
  }

  /// Empties every list and returns a snapshot that [restore] can bring back.
  LogSpyStoreSnapshot clearWithUndo() {
    final snapshot = LogSpyStoreSnapshot._(
      logs: _logs.toList(),
      errors: _errors.toList(),
      requests: _requests.toList(),
      routes: _routes.toList(),
      unseenErrors: _unseenErrors,
    );
    clear();
    return snapshot;
  }

  /// Restores [snapshot] ahead of any entries that arrived since it was taken.
  /// Calling this more than once for the same snapshot does nothing.
  void restore(LogSpyStoreSnapshot snapshot) {
    if (snapshot._restored || _disposed) return;
    snapshot._restored = true;
    final existingLogIds = {for (final e in _logs) e.id};
    final mergedLogs = <LogSpyLogEntry>[
      for (final e in snapshot.logs)
        if (!existingLogIds.contains(e.id)) e,
      ..._logs,
    ];
    final trimLogs = mergedLogs.length > maxLogs ? mergedLogs.length - maxLogs : 0;
    _logs
      ..clear()
      ..addAll(trimLogs > 0 ? mergedLogs.sublist(trimLogs) : mergedLogs);

    final existingErrorIds = {for (final e in _errors) e.id};
    final mergedErrors = <LogSpyLogEntry>[
      for (final e in snapshot.errors)
        if (!existingErrorIds.contains(e.id)) e,
      ..._errors,
    ];
    final trimErrors = mergedErrors.length > maxErrors ? mergedErrors.length - maxErrors : 0;
    _errors
      ..clear()
      ..addAll(trimErrors > 0 ? mergedErrors.sublist(trimErrors) : mergedErrors);

    final existingById = {for (final r in _requests) r.id: r};
    final snapshotReqIds = {for (final r in snapshot.requests) r.id};
    final mergedReqs = <LogSpyNetworkEntry>[
      for (final r in snapshot.requests) existingById[r.id] ?? r,
      for (final r in _requests)
        if (!snapshotReqIds.contains(r.id)) r,
    ];
    final trimReqs = mergedReqs.length > maxRequests ? mergedReqs.length - maxRequests : 0;
    _requests.clear();
    _requestsById.clear();
    _bodySizes.clear();
    _bodyTotal = 0;
    for (final r in trimReqs > 0 ? mergedReqs.sublist(trimReqs) : mergedReqs) {
      _requests.add(r);
      _requestsById[r.id] = r;
      _countBodies(r);
    }

    final mergedRoutes = <LogSpyRouteEntry>[...snapshot.routes, ..._routes];
    final trimRoutes = mergedRoutes.length > maxRoutes ? mergedRoutes.length - maxRoutes : 0;
    _routes
      ..clear()
      ..addAll(trimRoutes > 0 ? mergedRoutes.sublist(trimRoutes) : mergedRoutes);

    _unseenErrors = math.min(_unseenErrors + snapshot.unseenErrors, _errors.length);
    _schedule(now: true);
  }

  void _schedule({bool now = false}) {
    if (_disposed) return;
    if (now) {
      _notifyTimer?.cancel();
      _notifyTimer = null;
      notifyListeners();
      return;
    }
    _notifyTimer ??= Timer(const Duration(milliseconds: 150), () {
      _notifyTimer = null;
      if (!_disposed) notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _notifyTimer?.cancel();
    super.dispose();
  }
}
