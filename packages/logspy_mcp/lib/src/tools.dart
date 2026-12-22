import 'dart:async';
import 'dart:convert';

import 'api.dart';
import 'command.dart';
import 'device.dart' as dev;
import 'events.dart';
import 'format.dart';
import 'recording.dart';
import 'report.dart';
import 'session.dart';
import 'text.dart';
import 'views.dart';
import 'wait.dart';

const _levels = {'error', 'warn', 'info', 'log', 'debug'};

/// The tool handlers. Each one returns text for the agent, or throws
/// [LogspyException] with a readable message.
class LogspyTools {
  LogspyTools(this.api, this.sessions);

  final LogspyApi api;
  final SessionManager sessions;

  static String _str(Map<String, Object?> a, String key, {bool need = false}) {
    final v = a[key];
    if (v == null || (v is String && v.trim().isEmpty)) {
      if (need) throw LogspyException('"$key" is required.');
      return '';
    }
    if (v is! String) throw LogspyException('"$key" must be a string.');
    return v;
  }

  static int _limit(Map<String, Object?> a, {int fallback = 50}) {
    final v = a['limit'];
    if (v == null) return fallback;
    if (v is! num || v < 1) throw LogspyException('"limit" must be 1 or more.');
    return v.toInt() > 1000 ? 1000 : v.toInt();
  }

  static bool _bool(Map<String, Object?> a, String key) => a[key] == true;

  static List<T> _tail<T>(List<T> list, int n) =>
      list.length <= n ? list : list.sublist(list.length - n);

  // ---- devices

  static String osOf(String name) => dev.osOf(name);

  static String sdkOf(String name) => dev.sdkOf(name);

  static String _describe(dev.LogspyDevice d) {
    final out =
        StringBuffer()
          ..writeln('address: ${d.address}')
          ..writeln('  project: ${oneLine(d.project)}')
          ..writeln('  title: ${oneLine(d.title)}')
          ..writeln('  device: ${oneLine(d.name)}')
          ..writeln('  os: ${d.os}')
          ..writeln('  sdk: ${d.sdk}')
          ..writeln('  device connected: ${d.connected}')
          ..writeln('  debugger connected: ${d.watched}')
          ..writeln('  last active: ${d.lastActive ?? '-'}')
          ..writeln('  tracking: ${d.trackingLabel}')
          ..writeln('  remote control: ${d.remoteControl.name}');
    if (d.recordingSince != null) {
      out.writeln('  recording since: ${d.recordingSince!.toIso8601String()}');
    }
    if (d.user != null) out.writeln('  user: ${oneLine(d.user!)}');
    if (d.traits.isNotEmpty) {
      out.writeln('  traits: ${oneLine(jsonEncode(d.traits))}');
    }
    return out.toString();
  }

  Future<String> listDevices(Map<String, Object?> a) async {
    final rooms = await sessions.rooms(project: _str(a, 'project'));
    if (rooms.isEmpty) {
      return 'No devices are connected to the server right now.';
    }
    return '${rooms.length} device(s):\n'
        '${wrapDeviceData(rooms.map((r) => _describe(r.$1)).join('\n').trimRight())}';
  }

  Future<String> deviceStatus(Map<String, Object?> a) async {
    final (d, _) = await sessions.resolve(_str(a, 'address', need: true));
    final out = StringBuffer(_describe(d));
    var note = '';
    if (d.remoteControl != dev.RemoteControl.unsupported && d.connected) {
      try {
        final reply = await _command(a, '/status');
        out.writeln('device says:\n${reply.text}');
      } on LogspyException catch (e) {
        note = '\nThe device did not report its status: ${e.message}';
      }
    }
    return '${wrapDeviceData(out.toString().trimRight())}$note';
  }

  Future<String> listActions(Map<String, Object?> a) async {
    final (d, _) = await sessions.resolve(_str(a, 'address', need: true));
    switch (d.remoteControl) {
      case dev.RemoteControl.off:
        return '${dev.remoteControlOffMessage} Its actions cannot be run.';
      case dev.RemoteControl.unsupported:
        return dev.oldSdkMessage;
      case dev.RemoteControl.on:
    }
    if (d.actions.isEmpty) return 'The app registered no actions.';
    return '${d.actions.length} action(s):\n'
        '${wrapDeviceData(d.actions.map(oneLine).join('\n'))}';
  }

  // ---- console

  Future<String> readConsole(Map<String, Object?> a) async {
    final level = _str(a, 'level');
    if (level.isNotEmpty && !_levels.contains(level)) {
      throw LogspyException('"level" must be one of ${_levels.join(', ')}.');
    }
    final search = _str(a, 'search').toLowerCase();
    final limit = _limit(a);
    final s = await sessions.session(_str(a, 'address', need: true));
    final rows = <String>[];
    for (final item in s.cache.console) {
      if (level.isNotEmpty && item['logType'] != level) continue;
      final text = consoleDisplay(item);
      if (search.isNotEmpty && !text.toLowerCase().contains(search)) continue;
      rows.add(
        '${formatTime(item['time'])} '
        '${'${item['logType'] ?? 'log'}'.toUpperCase()} '
        '${truncate(text, maxConsoleLine)}',
      );
    }
    return _withHeader(
      s,
      rows,
      limit,
      'console line(s)',
      'Newest last. Cache keeps the last $maxConsole lines.',
    );
  }

  Future<String> readErrors(Map<String, Object?> a) async {
    final limit = _limit(a, fallback: 20);
    final s = await sessions.session(_str(a, 'address', need: true));
    final rows = <String>[];
    for (final item in s.cache.console) {
      if (item['logType'] != 'error') continue;
      final route = item['url'] == null ? '' : '\nroute: ${item['url']}';
      rows.add(
        '${formatTime(item['time'])} ERROR\n'
        '${truncate(consoleDisplay(item), 8000)}$route',
      );
    }
    return _withHeader(
      s,
      rows,
      limit,
      'error(s)',
      'Newest last.',
      separator: '\n\n',
    );
  }

  String _withHeader(
    RoomSession s,
    List<String> rows,
    int limit,
    String noun,
    String note, {
    String separator = '\n',
  }) {
    final dev = s.deviceOnline ? '' : ' The device is offline right now.';
    if (rows.isEmpty) return 'No matching $noun.$dev';
    final shown = _tail(rows, limit);
    final off =
        s.cache.console.isEmpty && s.cache.network.isEmpty
            ? ' Nothing has arrived: check device_status, tracking may be off.'
            : '';
    return 'Showing ${shown.length} of ${rows.length} $noun. $note$dev$off\n\n'
        '${wrapDeviceData(shown.join(separator))}';
  }

  // ---- network

  List<Map<String, Object?>> _requests(RoomSession s) =>
      s.cache.networkSorted();

  Future<String> readNetwork(Map<String, Object?> a) async {
    final failedOnly = _bool(a, 'failed_only');
    final search = _str(a, 'search').toLowerCase();
    final limit = _limit(a);
    final s = await sessions.session(_str(a, 'address', need: true));
    final rows = <String>[];
    for (final r in _requests(s)) {
      if (failedOnly && !isFailed(r)) continue;
      if (search.isNotEmpty &&
          !('${r['url']} ${r['method']}'.toLowerCase().contains(search))) {
        continue;
      }
      rows.add(networkLine(r));
    }
    return _withHeader(
      s,
      rows,
      limit,
      'request(s)',
      'Oldest first. Use get_request with the id for details.',
    );
  }

  static Map<String, Object?> _oneRequest(
    List<Map<String, Object?>> all,
    String id,
  ) {
    final exact = all.where((r) => '${r['id']}' == id).toList();
    final hits =
        exact.isNotEmpty
            ? exact
            : all.where((r) => '${r['id']}'.startsWith(id)).toList();
    if (hits.isEmpty) {
      throw LogspyNotFoundException(
        'No request with id "${oneLine(id)}" in the cache. Call '
        'read_network to list ids.',
      );
    }
    if (hits.length > 1) {
      throw LogspyNotFoundException(
        '"${oneLine(id)}" matches ${hits.length} requests. Use the full id.',
      );
    }
    return hits.first;
  }

  Future<String> getRequest(Map<String, Object?> a) async {
    final id = _str(a, 'id', need: true);
    final s = await sessions.session(_str(a, 'address', need: true));
    return wrapDeviceData(describeRequest(_oneRequest(_requests(s), id)));
  }

  // ---- routes, system

  Future<String> readRoutes(Map<String, Object?> a) async {
    final limit = _limit(a);
    final s = await sessions.session(_str(a, 'address', need: true));
    final rows = <String>[];
    for (final item in s.cache.console) {
      final step = RouteStep.parse(consoleText(item));
      if (step == null) continue;
      final json = step.jsonUrl.isEmpty ? '' : ' json: ${step.jsonUrl}';
      rows.add(
        '${formatTime(step.timeMs ?? item['time'])} ${step.operation} '
        '${step.kind} "${step.name}" ${step.address}$json',
      );
    }
    return _withHeader(s, rows, limit, 'navigation step(s)', 'Oldest first.');
  }

  Future<String> readSystem(Map<String, Object?> a) async {
    final s = await sessions.session(_str(a, 'address', need: true));
    final out = StringBuffer();
    if (s.cache.clientInfo != null) {
      out
        ..writeln('## Client')
        ..writeln(flatten(s.cache.clientInfo).join('\n'))
        ..writeln();
    }
    if (s.cache.system != null) {
      out
        ..writeln('## System')
        ..writeln(flatten(s.cache.system).join('\n'));
    }
    for (final e in s.cache.storage.entries) {
      out
        ..writeln()
        ..writeln('## ${e.key} (${e.value.length} entries)');
      for (final row in e.value) {
        if (row is Map) {
          out.writeln('${row['name']}: ${truncate('${row['value']}', 300)}');
        }
      }
    }
    var text = out.toString().trim();
    if (text.isNotEmpty) text = wrapDeviceData(text);
    if (text.isEmpty) {
      return 'No system data received.'
          '${s.deviceOnline ? '' : ' The device is offline right now.'}';
    }
    return text;
  }

  // ---- recordings

  Future<String> listRecordings(Map<String, Object?> a) async {
    final limit = _limit(a, fallback: 20);
    final logs = [
      for (final l in await api.listRecordings(size: limit))
        LogspyRecording.fromLog(l),
    ];
    if (logs.isEmpty) return 'No recordings are uploaded.';
    final out = StringBuffer();
    for (final l in logs) {
      out
        ..writeln()
        ..writeln('fileId: ${oneLine(l.fileId)}')
        ..writeln('  title: ${oneLine(l.title)}')
        ..writeln('  note: ${oneLine(l.note)}')
        ..writeln('  device: ${oneLine(l.device)}')
        ..writeln('  created: ${l.createdAt ?? '-'}')
        ..writeln('  size: ${l.size ?? '-'} bytes');
    }
    return '${logs.length} recording(s), newest first:\n'
        '${wrapDeviceData(out.toString().trim())}';
  }

  Future<String> getRecording(Map<String, Object?> a) async {
    final fileId = _str(a, 'file_id', need: true);
    final requestId = _str(a, 'request_id');
    final limit = _limit(a);
    final typesArg = a['types'];
    final types =
        typesArg is List
            ? typesArg.map((e) => '$e').toSet()
            : {'console', 'network'};
    final bad = types.difference({'console', 'network'});
    if (bad.isNotEmpty) {
      throw LogspyException('"types" may only hold console and network.');
    }
    final rec = Recording.parse(fileId, await api.downloadRecording(fileId));
    if (requestId.isNotEmpty) {
      return wrapDeviceData(
        describeRequest(_oneRequest(rec.requests, requestId)),
      );
    }
    final meta = rec.meta;
    final out = StringBuffer();
    if (meta != null) {
      for (final k in ['title', 'remark', 'url', 'ua']) {
        if ('${meta[k] ?? ''}'.isNotEmpty) out.writeln('$k: ${meta[k]}');
      }
      if (meta['startTime'] != null) {
        out.writeln(
          'time: ${formatTime(meta['startTime'])} to '
          '${formatTime(meta['endTime'])}',
        );
      }
    }
    final errors = rec.console.where((i) => i['logType'] == 'error').length;
    final failed = rec.requests.where(isFailed).length;
    out.writeln('console: ${rec.console.length} line(s), $errors error(s)');
    out.writeln('network: ${rec.requests.length} request(s), $failed failed');
    if (rec.broken > 0) {
      out.writeln('${rec.broken} item(s) could not be decoded.');
    }
    if (types.contains('console') && rec.console.isNotEmpty) {
      final shown = _tail(rec.console, limit);
      out.writeln('\n## Console (last ${shown.length}, newest last)');
      for (final i in shown) {
        out.writeln(
          '${formatTime(i['time'])} '
          '${'${i['logType'] ?? 'log'}'.toUpperCase()} '
          '${truncate(consoleDisplay(i), maxConsoleLine)}',
        );
      }
    }
    if (types.contains('network') && rec.requests.isNotEmpty) {
      final shown = _tail(rec.requests, limit);
      out.writeln('\n## Network (last ${shown.length}, oldest first)');
      for (final r in shown) {
        out.writeln(networkLine(r));
      }
    }
    return 'Recording ${oneLine(fileId)}\n'
        '${wrapDeviceData(out.toString().trimRight())}';
  }

  // ---- waiting and reports

  Future<String> waitFor(Map<String, Object?> a) async {
    String? text(String key) {
      final v = _str(a, key);
      return v.isEmpty ? null : v;
    }

    final condition = WaitCondition(
      log: text('log'),
      request: text('request'),
      error: _bool(a, 'error'),
      route: text('route'),
    );
    final seconds = a['timeout_seconds'] ?? 30;
    if (seconds is! num || seconds < 1 || seconds > 60) {
      throw LogspyException('"timeout_seconds" must be from 1 to 60.');
    }
    final (d, _) = await sessions.resolve(_str(a, 'address', need: true));
    final since = sessions.markFor(d.address);
    final s = await sessions.session(d.address);
    final match = await waitForEvent(
      s,
      condition,
      timeout: Duration(seconds: seconds.toInt()),
      since: since,
    );
    final data = match!.event.data;
    final line =
        match.event.kind == LogspyEventKind.network
            ? networkLine(data)
            : '${formatTime(data['time'])} '
                '${'${data['logType'] ?? 'log'}'.toUpperCase()} '
                '${truncate(consoleDisplay(data), maxConsoleLine)}';
    return 'Matched ${match.matched}:\n${wrapDeviceData(line)}';
  }

  Future<String> bugReport(Map<String, Object?> a) async {
    final (d, _) = await sessions.resolve(_str(a, 'address', need: true));
    final s = await sessions.session(d.address);
    return wrapDeviceData(buildBugReport(d, s));
  }

  // ---- control

  Future<CommandReply> _command(Map<String, Object?> a, String text) async {
    final (d, room) = await sessions.resolve(_str(a, 'address', need: true));
    return sendRoomCommand(api, d, room, text, roomSecret: sessions.roomSecret);
  }

  Future<String> _control(Map<String, Object?> a, String text) async {
    final reply = await _command(a, text);
    final body = 'The device replied:\n${wrapDeviceData(reply.text)}';
    if (!reply.ok) throw LogspyException(body);
    return body;
  }

  Future<String> setTracking(Map<String, Object?> a) {
    final on = a['enabled'];
    if (on is! bool) throw LogspyException('"enabled" must be true or false.');
    return _control(a, '/tracking ${on ? 'on' : 'off'}');
  }

  Future<String> startRecording(Map<String, Object?> a) =>
      _control(a, '/record start');

  Future<String> saveRecording(Map<String, Object?> a) =>
      _control(a, '/record save ${oneLine(_str(a, 'note', need: true))}');

  Future<String> cancelRecording(Map<String, Object?> a) =>
      _control(a, '/record cancel');

  Future<String> runAction(Map<String, Object?> a) =>
      _control(a, '/run ${oneLine(_str(a, 'name', need: true))}');
}
