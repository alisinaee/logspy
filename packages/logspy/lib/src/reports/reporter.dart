// Sends errors and failed requests to the server, when the panel switched that
// on and the app allows it. Nothing here runs while reports are off.
import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../core/runtime.dart';
import '../core/version.dart';
import '../model/entries.dart';
import '../model/websocket_entry.dart';
import '../platform/last_run_store_base.dart';
import '../platform/platform.dart' as platform;
import 'event.dart';

/// Result of manually uploading an issue report from the device.
class LogSpyIssueReportResult {
  /// Creates a result.
  const LogSpyIssueReportResult({
    required this.ok,
    this.issueId,
    this.error,
    this.statusCode = 0,
  });

  /// Whether the server accepted the report.
  final bool ok;

  /// Grouped issue ID returned by the server, when available.
  final String? issueId;

  /// Readable error message when [ok] is false.
  final String? error;

  /// HTTP status code, or 0 for network errors.
  final int statusCode;
}

/// Turns captured errors and failed requests into events, and posts them.
class LogSpyReporter {
  /// Creates a reporter for [runtime]. Without a [store] nothing survives a
  /// restart.
  LogSpyReporter(this.runtime, this._client, this._store);

  /// The owning runtime.
  final LogSpyRuntime runtime;

  final http.Client _client;
  final LastRunStore? _store;

  /// The clock. Tests replace it.
  DateTime Function() now = DateTime.now;

  /// A repeat within this time joins the event that was not sent yet.
  static const Duration collapseWindow = Duration(seconds: 10);

  /// How soon after an error it is sent, so that repeats go along.
  static const Duration sendDelay = Duration(seconds: 2);

  /// Most events made in an hour.
  static const int maxPerHour = 100;

  /// Part of [maxPerHour] that only crashes can use (uncaught and Flutter
  /// errors). A flood of logged errors or failed requests cannot use it up, so
  /// the crash that comes later is still reported.
  static const int crashReserve = 30;

  /// Most events waiting in memory.
  static const int maxQueue = 50;

  /// Minimum delay between automatic screenshots to avoid stalling frames.
  static const Duration autoScreenshotCooldown = Duration(seconds: 5);

  static const int _maxBatch = 20;
  static const int _maxPostBytes = 1500 * 1000;
  static const int _maxStored = 20;
  static const int _maxStoredBytes = 200 * 1024;
  static const int _defaultCrumbs = 20;
  static const Duration _minBackOff = Duration(seconds: 5);
  static const Duration _maxBackOff = Duration(minutes: 5);
  static const String _slot = 'reports';

  final List<_Pending> _queue = [];
  final ListQueue<Map<String, Object?>> _crumbs = ListQueue();
  final ListQueue<DateTime> _made = ListQueue();
  final Map<String, _Window> _windows = {};

  Timer? _timer;
  DateTime? _notBefore;
  DateTime? _lastAutoShot;
  Duration _backOff = Duration.zero;
  bool _sending = false;
  // The server said no; asked again after the settings change.
  bool _refused = false;
  bool _loading = false;
  bool _disposed = false;
  Future<void> _io = Future.value();

  bool get _allowed =>
      runtime.config.allowReports && runtime.endpoints.hasServer && !_refused && !_disposed;
  bool get _errors => _allowed && runtime.remoteSettings.reports.errors == true;
  bool get _requests => _allowed && runtime.remoteSettings.reports.requests == true;
  bool get _autoScreenshot =>
      _allowed &&
      runtime.config.allowScreenshot &&
      runtime.remoteSettings.reports.autoScreenshot == true;

  int get _crumbLimit =>
      math.min(runtime.remoteSettings.reports.breadcrumbs ?? _defaultCrumbs, maxCrumbs);

  bool _isOn(_Pending item) => item.event['kind'] == 'request' ? _requests : _errors;

  /// Events waiting to be sent.
  int get waiting => _queue.length;

  // ---------------------------------------------------------------------
  // What happens in the app

  /// A console line. [type] is the class of the error, when it is known.
  void log(LogSpyLogEntry entry, {String? type, required String route}) {
    if (!_errors && !_requests) return;
    if (!entry.isError) {
      _crumb(entry.time, 'log', entry.level.name == 'warn' ? 'warn' : 'info', entry.text);
      return;
    }
    // Talker's Dio logger writes each failed request as an error too. The
    // request itself is the report.
    if (entry.source == LogSpySource.talker && entry.tag == 'http-error') return;
    if (_errors) {
      final stack = entry.stackTrace;
      final name = type ?? errorTypeFromText(entry.text);
      final source =
          entry.source == LogSpySource.debugPrint ? LogSpySource.print.name : entry.source.name;
      final head = stack == null ? '' : stack.split('\n').take(3).join('\n');
      _add(
        'error\n$name\n${entry.text}\n$head',
        () => {
          'kind': 'error',
          'source': source,
          'type': clip(name, maxType),
          'message': clip(entry.text, maxMessage),
          if (stack != null && stack.isNotEmpty) 'stack': clip(stack, maxStack),
        },
        time: entry.time,
        route: route,
        crash:
            entry.source == LogSpySource.uncaughtError || entry.source == LogSpySource.flutterError,
      );
    }
    _crumb(entry.time, 'error', 'error', entry.text);
  }

  /// A navigation step, scrubbed already.
  void step(LogSpyRouteEntry entry) {
    if (!_errors && !_requests) return;
    _crumb(
      entry.time,
      'route',
      'info',
      [entry.operation, entry.kind, entry.name, entry.address]
          .where((part) => part.isNotEmpty)
          .join(' '),
    );
  }

  /// A request that has finished.
  void request(LogSpyNetworkEntry entry, {required String route}) {
    if (!_errors && !_requests) return;
    if (entry is LogSpyWebSocketEntry || !entry.isDone || entry.dropped) return;
    if (runtime.paused || !runtime.tracking.value) return;
    if (runtime.endpoints.owns(entry.url)) return;
    final status = entry.brokeOff ? 0 : entry.status;
    if (status == 0 && (entry.error == null || _cancelled(entry.error!))) return;
    final url = clip(entry.url.toString(), maxUrl);
    final ms = entry.duration?.inMilliseconds ?? 0;
    final failed = status == 0 || status >= 500;
    final time = entry.endTime ?? now();
    if (failed && _requests) {
      final statusText = entry.brokeOff ? 'Failed' : entry.statusText;
      _add(
        'request\n${entry.method}\n$url\n$status',
        () => {
          'kind': 'request',
          'source': entry.source == 'dio' || entry.source == 'io' || entry.source == 'http'
              ? 'api'
              : 'integration',
          'type': status == 0 ? 'NoAnswer' : 'HttpError',
          'message': clip(entry.error ?? '$status $statusText'.trim(), maxMessage),
          'request': {
            'method': entry.method,
            'url': url,
            'status': status,
            'statusText': clip(statusText, maxName),
            'durationMs': ms,
          },
        },
        time: time,
        route: route,
      );
    }
    _crumb(
      time,
      'request',
      entry.isFailed ? 'error' : 'info',
      '${entry.method} $url ${status == 0 ? 'failed' : status} ($ms ms)',
    );
  }

  // A request the app gave up itself says nothing about the server. So does the
  // row LOGSPY closes when an interceptor sends a request again.
  static final RegExp _givenUp = RegExp(
    r'cancel|RequestAbortedException|request (has been |was )?aborted|^Aborted$|'
    'Sent again by another interceptor',
    caseSensitive: false,
  );

  bool _cancelled(String error) => _givenUp.hasMatch(error);

  void _crumb(DateTime time, String kind, String level, String text) {
    final limit = _crumbLimit;
    if (limit > 0) {
      _crumbs.add({
        'time': time.millisecondsSinceEpoch,
        'kind': kind,
        'level': level,
        'text': clip(text, maxCrumbText),
      });
    }
    while (_crumbs.length > limit) {
      _crumbs.removeFirst();
    }
  }

  void _add(
    String key,
    Map<String, Object?> Function() build, {
    required DateTime time,
    required String route,
    bool crash = false,
  }) {
    final at = now();
    _windows.removeWhere((_, w) => at.difference(w.start) >= collapseWindow);
    final window = _windows[key];
    final same = window?.item;
    if (same != null && !same.sending && _queue.contains(same)) {
      same.event['count'] = (same.event['count']! as int) + 1;
      return;
    }
    _made.removeWhere((t) => at.difference(t) >= const Duration(hours: 1));
    if (_made.length >= (crash ? maxPerHour : maxPerHour - crashReserve)) return;
    _made.add(at);
    final limit = _crumbLimit;
    final crumbs = _crumbs.toList();
    final system = runtime.system?.sections['App'];
    final item = _Pending(
      {
        'id': uuid(),
        'time': time.millisecondsSinceEpoch,
        'count': 1,
        ...build(),
        if (route.isNotEmpty) 'route': clip(route, maxRoute),
        'crumbs': crumbs.sublist(math.max(0, crumbs.length - limit)),
      },
      app: {
        for (final e in const {'name': 'Name', 'version': 'Version', 'build': 'Build'}.entries)
          if (system?[e.value] case final value?) e.key: clip(value, maxName),
      },
      user: runtime.userId,
      // A repeat of an event that has gone waits out the window, so that the
      // ones after it join it.
      due: window == null ? at.add(sendDelay) : window.start.add(collapseWindow),
    );
    if (window == null) {
      _windows[key] = _Window(at, item);
    } else {
      window.item = item;
    }
    _queue.add(item);
    while (_queue.length > maxQueue) {
      _queue.removeAt(0);
    }
    // At once, in case the app does not live long enough to send it.
    _save();
    if (_autoScreenshot &&
        (_lastAutoShot == null || at.difference(_lastAutoShot!) >= autoScreenshotCooldown)) {
      _lastAutoShot = at;
      unawaited(_attachAutoScreenshot(item));
    }
    _arm();
  }

  Future<void> _attachAutoScreenshot(_Pending item) async {
    try {
      final dataUrl = await runtime.takeScreenshot();
      if (dataUrl == null || dataUrl.isEmpty || _disposed || item.sending) return;
      item.event['screenshot'] = dataUrl;
      item.event['screenshotSource'] = 'auto';
    } catch (_) {}
  }

  /// Uploads a manual user/QA issue report (with optional screenshot) immediately.
  Future<LogSpyIssueReportResult> submitManualReport({
    required String title,
    String? note,
    String severity = 'medium',
    String? screenshotDataUrl,
    String? screenshotCaption,
    bool includeBreadcrumbs = true,
  }) async {
    if (!runtime.config.allowReports) {
      return const LogSpyIssueReportResult(
        ok: false,
        error: 'Reports are disabled in LogSpyConfig.',
      );
    }
    if (!runtime.endpoints.hasServer) {
      return const LogSpyIssueReportResult(
        ok: false,
        error: 'No LOGSPY server configured.',
      );
    }
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) {
      return const LogSpyIssueReportResult(ok: false, error: 'Title is required.');
    }
    final rules = runtime.scrubber;
    final cleanNote = note?.trim() ?? '';
    final message = cleanNote.isEmpty ? cleanTitle : '$cleanTitle\n\n$cleanNote';
    final sev = severity.trim().isEmpty ? 'medium' : severity.trim().toUpperCase();
    final route = runtime.store.routes.isNotEmpty ? runtime.store.routes.last.address : '';
    final limit = _crumbLimit;
    final crumbs = includeBreadcrumbs && limit > 0
        ? _crumbs.toList().sublist(math.max(0, _crumbs.length - limit))
        : const <Map<String, Object?>>[];
    final event = scrubEvent({
      'id': uuid(),
      'time': now().millisecondsSinceEpoch,
      'count': 1,
      'kind': 'error',
      'source': 'manual',
      'type': clip('ManualReport:$sev', maxType),
      'message': clip(message, maxMessage),
      if (route.isNotEmpty) 'route': clip(route, maxRoute),
      'crumbs': crumbs,
      if (screenshotDataUrl != null && screenshotDataUrl.isNotEmpty) ...{
        'screenshot': screenshotDataUrl,
        'screenshotSource': 'manual',
        if (screenshotCaption != null && screenshotCaption.trim().isNotEmpty)
          'screenshotCaption': clip(screenshotCaption.trim(), maxCrumbText),
      },
    }, rules);
    final system = runtime.system;
    final appFacts = system?.sections['App'];
    final deviceFacts = system?.sections['Device'];
    final os = system?.os ?? platform.osName;
    final osName = const {
          'android': 'Android',
          'ios': 'iOS',
          'macos': 'macOS',
          'windows': 'Windows',
          'linux': 'Linux',
        }[os] ??
        os;
    final model = deviceFacts?['Model'] ?? deviceFacts?['Computer'] ?? deviceFacts?['Distribution'];
    final address = runtime.socket.room?.address ?? 'device-${uuid()}';
    final body = jsonEncode({
      'v': 1,
      'project': runtime.config.project,
      'sdk': {'name': 'logspy-flutter', 'version': logspyVersion},
      'app': {
        for (final e in const {'name': 'Name', 'version': 'Version', 'build': 'Build'}.entries)
          if (appFacts?[e.value] case final value?) e.key: clip(rules.patterns(value), maxName),
      },
      'device': {
        'id': address,
        'name': clip(rules.patterns(model ?? (platform.isWeb ? 'Web browser' : osName)), maxName),
        'os': osName,
        'osVersion': system?.osVersion ?? platform.osVersion,
      },
      if (runtime.userId != null) 'user': clip(rules.patterns(runtime.userId!), maxName),
      'events': [event],
    });
    final ingestKey = runtime.config.ingestKey;
    try {
      final response = await _client
          .post(
            runtime.endpoints.reports,
            headers:
                (ingestKey != null && ingestKey.isNotEmpty) ? {'X-LogSpy-Key': ingestKey} : null,
            body: body,
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        String? issueId;
        try {
          final parsed = jsonDecode(response.body);
          if (parsed is Map && parsed['data'] is Map) {
            final ids = (parsed['data'] as Map)['issueIds'];
            if (ids is List && ids.isNotEmpty && ids.first is String) {
              issueId = ids.first as String;
            }
          }
        } catch (_) {}
        return LogSpyIssueReportResult(
          ok: true,
          issueId: issueId,
          statusCode: response.statusCode,
        );
      }
      String msg = 'HTTP ${response.statusCode}';
      try {
        final parsed = jsonDecode(response.body);
        if (parsed is Map &&
            parsed['message'] is String &&
            (parsed['message'] as String).isNotEmpty) {
          msg = parsed['message'] as String;
        }
      } catch (_) {}
      return LogSpyIssueReportResult(
        ok: false,
        error: msg,
        statusCode: response.statusCode,
      );
    } catch (error) {
      return LogSpyIssueReportResult(ok: false, error: '$error');
    }
  }

  // ---------------------------------------------------------------------
  // What happens around it

  /// The settings changed: what is now off is forgotten.
  void settingsChanged() {
    _refused = false;
    final errors = _errors;
    final requests = _requests;
    if (!errors && !requests) _crumbs.clear();
    // Before the server's settings are known, kept events stay kept.
    if (runtime.remoteSettings.version > 0) _prune();
    _arm();
  }

  void _prune() {
    final before = _queue.length;
    _queue.removeWhere((item) => !_isOn(item));
    if (_queue.length != before) _save();
  }

  /// New privacy rules: what waits is scrubbed with them, on disk too.
  void rewrite() {
    if (_queue.isEmpty && _crumbs.isEmpty) return;
    final rules = runtime.scrubber;
    for (final item in _queue) {
      item.event = scrubEvent(item.event, rules);
    }
    final crumbs = [
      for (final c in _crumbs) {...c, 'text': clip(rules.console('${c['text']}'), maxCrumbText)},
    ];
    _crumbs
      ..clear()
      ..addAll(crumbs);
    _save();
  }

  /// The server answers again: no reason to wait longer.
  void reconnected() {
    _notBefore = null;
    _backOff = Duration.zero;
    _arm();
  }

  /// The app goes to the background: send what waits now.
  void background() {
    if (_queue.isEmpty) return;
    _save();
    unawaited(flush(all: true));
  }

  /// Stops the timer.
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
  }

  // ---------------------------------------------------------------------
  // Sending

  void _arm() {
    _timer?.cancel();
    _timer = null;
    if (_sending || _disposed) return;
    DateTime? next;
    for (final item in _queue) {
      if (!_isOn(item)) continue;
      if (next == null || item.due.isBefore(next)) next = item.due;
    }
    if (next == null) return;
    final notBefore = _notBefore;
    if (notBefore != null && notBefore.isAfter(next)) next = notBefore;
    final wait = next.difference(now());
    _timer = Timer(wait.isNegative ? Duration.zero : wait, () => unawaited(flush()));
  }

  /// Posts what is due, or everything with [all]. Never throws.
  Future<void> flush({bool all = false}) async {
    if (_sending || _disposed) return;
    final at = now();
    if (_notBefore?.isAfter(at) ?? false) return _arm();
    try {
      final batch = <_Pending>[];
      final post = _post(at, all, batch);
      // No room yet: it tells the server which device this is.
      if (post == null) {
        if (batch.isNotEmpty) _notBefore = at.add(_minBackOff);
        return _arm();
      }
      _sending = true;
      for (final item in batch) {
        item.sending = true;
      }
      int status = 0;
      String? retryAfter;
      try {
        // No content type of our own: a plain text post needs no preflight.
        final ingestKey = runtime.config.ingestKey;
        final response = await _client
            .post(
              runtime.endpoints.reports,
              headers:
                  (ingestKey != null && ingestKey.isNotEmpty) ? {'X-LogSpy-Key': ingestKey} : null,
              body: post,
            )
            .timeout(const Duration(seconds: 10));
        status = response.statusCode;
        retryAfter = response.headers['retry-after'];
      } catch (_) {}
      _sending = false;
      for (final item in batch) {
        item.sending = false;
      }
      if (_disposed) return;
      _answered(status, retryAfter, batch);
    } catch (error) {
      _sending = false;
      runtime.diagnostics.warn('Reports: internal error, ignored: $error');
    }
  }

  // The body of the next post, its events in [batch].
  String? _post(DateTime at, bool all, List<_Pending> batch) {
    final due = [
      for (final item in _queue)
        if (_isOn(item) && (all || !item.due.isAfter(at))) item,
    ];
    if (due.isEmpty) return null;
    final rules = runtime.scrubber;
    final app = jsonEncode(due.first.app);
    final user = due.first.user;
    final events = <Map<String, Object?>>[];
    var bytes = 2000;
    for (final item in due) {
      if (events.length >= _maxBatch) break;
      if (item.user != user || jsonEncode(item.app) != app) continue;
      final event = scrubEvent(item.event, rules);
      final size = utf8.encode(jsonEncode(event)).length + 1;
      if (events.isNotEmpty && bytes + size > _maxPostBytes) break;
      bytes += size;
      events.add(event);
      batch.add(item);
    }
    final address = runtime.socket.room?.address;
    if (address == null) return null;
    final system = runtime.system;
    final facts = system?.sections['Device'];
    final os = system?.os ?? platform.osName;
    final osName = const {
          'android': 'Android',
          'ios': 'iOS',
          'macos': 'macOS',
          'windows': 'Windows',
          'linux': 'Linux',
        }[os] ??
        os;
    final model = facts?['Model'] ?? facts?['Computer'] ?? facts?['Distribution'];
    return jsonEncode({
      'v': 1,
      'project': runtime.config.project,
      'sdk': {'name': 'logspy-flutter', 'version': logspyVersion},
      'app': {
        for (final e in due.first.app.entries) e.key: clip(rules.patterns(e.value), maxName),
      },
      'device': {
        'id': address,
        'name': clip(rules.patterns(model ?? (platform.isWeb ? 'Web browser' : osName)), maxName),
        'os': osName,
        'osVersion': system?.osVersion ?? platform.osVersion,
      },
      if (user != null) 'user': clip(rules.patterns(user), maxName),
      'events': events,
    });
  }

  void _answered(int status, String? retryAfter, List<_Pending> batch) {
    if (status == 403) {
      _refused = true;
      _queue.clear();
      _crumbs.clear();
    } else if (status == 0 || status == 429 || status >= 500) {
      final doubled = _backOff * 2;
      _backOff = doubled < _minBackOff
          ? _minBackOff
          : doubled > _maxBackOff
              ? _maxBackOff
              : doubled;
      var wait = _backOff;
      final asked = int.tryParse(retryAfter ?? '');
      if (asked != null && Duration(seconds: asked) > wait) {
        wait = Duration(seconds: math.min(asked, _maxBackOff.inSeconds));
      }
      _notBefore = now().add(wait);
    } else {
      // Taken, or never to be taken.
      _queue.removeWhere(batch.contains);
      _backOff = Duration.zero;
      _notBefore = null;
    }
    _save();
    _arm();
  }

  // ---------------------------------------------------------------------
  // What could not be sent

  /// Reads what the last run could not send. Call it before the first event.
  Future<void> load() {
    final store = _store;
    if (store == null || _disposed) return _io;
    _loading = true;
    return _io = _io.then((_) async {
      if (!runtime.config.allowReports) return store.delete(_slot);
      final text = await store.read(_slot).timeout(const Duration(seconds: 3));
      if (text == null || text.isEmpty || _disposed) return;
      final saved = jsonDecode(text);
      if (saved is! Map || saved['server'] != runtime.endpoints.httpBase) return;
      final items = saved['items'];
      if (items is! List) return;
      final due = now().add(sendDelay);
      final old = <_Pending>[];
      for (final item in items.take(_maxStored)) {
        if (item is! Map || item['event'] is! Map || item['app'] is! Map) continue;
        final user = item['user'];
        old.add(_Pending(
          (item['event'] as Map).cast<String, Object?>(),
          app: {for (final e in (item['app'] as Map).entries) '${e.key}': '${e.value}'},
          user: user is String ? user : null,
          due: due,
        ));
      }
      _queue.insertAll(0, old);
      while (_queue.length > maxQueue) {
        _queue.removeAt(0);
      }
      if (runtime.remoteSettings.version > 0) _prune();
      _arm();
    }).catchError((Object _) {});
  }

  // Writes the newest of what waits, in turn. Nothing before [load], or the
  // last run's events would be lost.
  void _save() {
    final store = _store;
    if (store == null || !_loading) return;
    _io = _io.then((_) async {
      final items = [
        for (final item in _queue.skip(math.max(0, _queue.length - _maxStored)))
          jsonEncode({
            'app': item.app,
            'user': item.user,
            'event': {
              for (final e in item.event.entries)
                if (e.key != 'screenshot') e.key: e.value,
            },
          }),
      ];
      final max = math.min(_maxStoredBytes, store.maxBytes);
      var bytes = items.fold(200, (sum, item) => sum + utf8.encode(item).length + 1);
      while (bytes > max && items.isNotEmpty) {
        bytes -= utf8.encode(items.removeAt(0)).length + 1;
      }
      if (items.isEmpty) return store.delete(_slot);
      final server = jsonEncode(runtime.endpoints.httpBase);
      await store.write(_slot, '{"server":$server,"items":[${items.join(',')}]}');
    }).catchError((Object _) {});
  }
}

class _Pending {
  _Pending(this.event, {required this.app, required this.user, required this.due});

  Map<String, Object?> event;
  final Map<String, String> app;
  final String? user;
  final DateTime due;
  bool sending = false;
}

class _Window {
  _Window(this.start, this.item);

  final DateTime start;
  _Pending item;
}
