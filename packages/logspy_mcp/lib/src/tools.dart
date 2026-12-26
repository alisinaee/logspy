import 'dart:async';
import 'dart:convert';

import 'api.dart';
import 'command.dart';
import 'device.dart' as dev;
import 'events.dart';
import 'format.dart';
import 'issues.dart';
import 'lab.dart';
import 'recording.dart';
import 'report.dart';
import 'session.dart';
import 'settings.dart';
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
    for (final item in s.cache.stepsAndErrors) {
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
    for (final item in s.cache.stepsAndErrors) {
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
        ..writeln('  app: ${oneLine(l.app)}')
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
    for (final (label, value) in rec.facts) {
      out.writeln('$label: $value');
    }
    if (meta?['startTime'] != null) {
      out.writeln(
        'time: ${formatTime(meta?['startTime'])} to '
        '${formatTime(meta?['endTime'])}',
      );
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

  // ---- issues

  static String? _choice(
    Map<String, Object?> a,
    String key,
    List<String> allowed,
  ) {
    final v = _str(a, key).trim();
    if (v.isEmpty) return null;
    if (!allowed.contains(v)) {
      throw LogspyException('"$key" must be one of ${allowed.join(', ')}.');
    }
    return v;
  }

  Future<String> listIssues(Map<String, Object?> a) async {
    final status = _choice(a, 'status', [...issueStatuses, 'all']) ?? 'open';
    final range = _choice(a, 'range', issueRanges) ?? '7d';
    final project = _str(a, 'project').trim();
    final search = _str(a, 'search').trim();
    final limit = _limit(a);
    final data = await api.listIssues({
      'project': project.isEmpty ? null : project,
      'status': status,
      'kind': _choice(a, 'kind', issueKinds),
      'range': range,
      'q': search.isEmpty ? null : search,
      'limit': limit > 200 ? 200 : limit,
    });
    final items = [
      if (data['items'] case final List<Object?> list)
        for (final i in list)
          if (i is Map) i,
    ];
    if (items.isEmpty) {
      return 'No matching issues in the last $range. Errors are stored only '
          'while reports are on (read_settings: reports.errors and '
          'reports.requests) and apps run a LOGSPY newer than 1.2.0.';
    }
    final rows = [
      for (final i in items)
        'id: ${i['id']}\n'
            '  title: ${oneLine('${i['title']}')}\n'
            '  kind: ${i['kind']}, status: ${issueStatusLabel(i)}\n'
            '  project: ${oneLine('${i['project']}')}\n'
            '  events: ${i['count']}, devices: ${i['devices']}, '
            'last seen: ${formatTime(i['lastSeen'])}, '
            'version: ${oneLine('${i['lastVersion'] ?? '-'}')}',
    ];
    return 'Showing ${items.length} of ${data['total']} issue(s), '
        'status $status, last $range.\n'
        '${wrapDeviceData(rows.join('\n'))}';
  }

  Future<String> getIssue(Map<String, Object?> a) async {
    final id = _str(a, 'id', need: true).trim();
    final range = _choice(a, 'range', issueRanges) ?? '7d';
    final detail = await api.getIssue(id, range: range);
    return wrapDeviceData(describeIssue(detail, range: range));
  }

  Future<String> setIssueStatus(Map<String, Object?> a) async {
    final raw = a['ids'];
    final ids = [
      if (raw is List)
        for (final id in raw)
          if (id is String && id.trim().isNotEmpty) id.trim(),
    ];
    if (ids.isEmpty || ids.length > 200) {
      throw LogspyException('"ids" must be a list of 1 to 200 issue ids.');
    }
    final status = _choice(a, 'status', issueStatuses);
    if (status == null) throw LogspyException('"status" is required.');
    final data = await api.setIssueStatus(ids, status);
    return 'Changed ${data['changed']} of ${ids.length} issue(s) to $status.';
  }

  // ---- settings and lab

  static Map<String, Object?> _objectArg(
    Map<String, Object?> a,
    String key, {
    bool need = false,
  }) {
    final v = a[key];
    if (v == null) {
      if (need) throw LogspyException('"$key" is required.');
      return const {};
    }
    if (v is! Map) {
      throw LogspyException('"$key" must be a JSON object.');
    }
    final out = v.cast<String, Object?>();
    if (need && out.isEmpty) {
      throw LogspyException('"$key" must not be empty.');
    }
    return out;
  }

  static Map<String, String>? _stringMapArg(
    Map<String, Object?> a,
    String key,
  ) {
    final v = a[key];
    if (v == null) return null;
    if (v is! Map) {
      throw LogspyException('"$key" must be a JSON object of strings.');
    }
    return {
      for (final e in v.entries)
        '${e.key}':
            e.value is String
                ? e.value as String
                : throw LogspyException('"$key.${e.key}" must be a string.'),
    };
  }

  Future<String> readSettings(Map<String, Object?> a) async {
    final project = _str(a, 'project').trim();
    final doc = await api.getSettings(
      project: project.isEmpty ? null : project,
    );
    final rawSettings =
        doc['settings'] is Map
            ? (doc['settings'] as Map).cast<String, Object?>()
            : const <String, Object?>{};
    final nonDefault = flattenSettings(rawSettings, onlyNonDefault: true);
    final projects =
        doc['projects'] is Map
            ? (doc['projects'] as Map).cast<String, Object?>()
            : const <String, Object?>{};
    final out =
        StringBuffer()
          ..writeln('version: ${doc['version'] ?? 0}')
          ..writeln(
            'scope: ${project.isEmpty ? 'global' : 'project:$project'}',
          );
    // The view of one project holds only its version and settings.
    if (doc.containsKey('editable')) {
      out.writeln('editable: ${doc['editable'] == true}');
    }
    if (doc.containsKey('historyCount')) {
      out.writeln('history count: ${doc['historyCount']}');
    }
    final updatedAt = doc['updatedAt'];
    if (updatedAt is String && updatedAt.isNotEmpty) {
      out.writeln('updated: $updatedAt');
    }
    final note = doc['note'];
    if (note is String && note.isNotEmpty) {
      out.writeln('note: ${oneLine(note)}');
    }
    if (nonDefault.isEmpty) {
      out.writeln('\nAll settings are at app defaults.');
    } else {
      out.writeln('\nNon-default settings (${nonDefault.length}):');
      for (final e in nonDefault.entries) {
        final meta = lookupSettingMeta(e.key);
        final rule = meta == null ? '' : ' [${meta.applies}, ${meta.security}]';
        out.writeln('  ${e.key}: ${oneLine(formatSettingValue(e.value))}$rule');
      }
      out.writeln('All other settings are at app defaults.');
    }
    if (project.isEmpty && projects.isNotEmpty) {
      final names = projects.keys.map(oneLine).toList()..sort();
      out.writeln('\nProject overrides: ${names.join(', ')}');
    }
    return out.toString().trimRight();
  }

  static String _formatLabRun(Map<String, Object?> run, {bool items = false}) {
    final secrets = (run['secrets']! as List).cast<Map<String, Object?>>();
    String named(String status) => [
      for (final s in secrets)
        if (s['status'] == status) oneLine('${s['label']}'),
    ].join(', ');
    final out =
        StringBuffer()..writeln(
          '  items: ${run['sent']} sent, ${run['dropped']} dropped, '
          '${run['cut']} cut; bytes ${run['bytesBefore']} -> '
          '${run['bytesAfter']}; redactions ${run['redactions']}',
        );
    for (final status in [labVisible, labHidden, labNotSent]) {
      final list = named(status);
      if (list.isNotEmpty) out.writeln('  $status: $list');
    }
    for (final note in run['notes']! as List) {
      out.writeln('  note: ${oneLine('$note')}');
    }
    for (final item in (run['items']! as List).cast<Map<String, Object?>>()) {
      final why = item['reason'] ?? item['cut'];
      if (!items && why == null) continue;
      out.writeln(
        '  - ${oneLine('${item['title']}')} x${item['count']} '
        '${item['state']}${why == null ? '' : ' (${oneLine('$why')})'}',
      );
      if (items && item['state'] == 'sent') {
        out.writeln('    ${truncate(oneLine('${item['sent']}'), 900)}');
      }
    }
    return out.toString().trimRight();
  }

  Future<String> simulateSettings(Map<String, Object?> a) async {
    final scenario = _str(a, 'scenario').trim();
    final overrides = {
      ..._objectArg(a, 'overrides'),
      ..._objectArg(a, 'draft'),
    };
    final compareWithServer = _bool(a, 'compare_with_server');
    final text = _str(a, 'text');
    final url = _str(a, 'url');
    final body = _str(a, 'body');
    final headers = _stringMapArg(a, 'headers');
    final isRequest =
        url.isNotEmpty ||
        body.isNotEmpty ||
        (headers != null && headers.isNotEmpty);
    final isCustom = text.isNotEmpty || isRequest;
    if (isCustom && scenario.isNotEmpty) {
      throw LogspyException(
        'Pass either "scenario" or custom payload fields '
        '(text, url, body, headers), not both.',
      );
    }
    if (text.isNotEmpty && isRequest) {
      throw LogspyException('Pass "text" or a request, not both.');
    }

    Map<String, Object?> base = const {};
    var baseLabel = 'no server settings';
    if (compareWithServer) {
      final doc = await api.getSettings();
      if (doc['settings'] is Map) {
        base = (doc['settings'] as Map).cast<String, Object?>();
      }
      baseLabel = 'server settings v${doc['version'] ?? 0}';
    }
    final compare = compareWithServer || overrides.isNotEmpty;
    final Map<String, Object?> result;
    try {
      result = runLab({
        'draft': overrides.isEmpty ? base : patchSettings(base, overrides),
        if (compare) 'published': base,
        if (a['app'] != null) 'app': a['app'],
        if (scenario.isNotEmpty && scenario != 'all') 'scenarios': [scenario],
        if (isCustom)
          'custom': {
            if (text.isNotEmpty) ...{
              'type': 'console',
              'line': text,
            } else ...{
              'type': 'request',
              'method': _str(a, 'method').isEmpty ? 'POST' : _str(a, 'method'),
              'url': url.isEmpty ? 'https://example.test/' : url,
              'headers': headers ?? const <String, String>{},
              'body': body,
            },
            if (a['secrets'] != null) 'secrets': a['secrets'],
          },
      });
    } on LabException catch (e) {
      throw LogspyException(e.message);
    }
    final scenarios =
        (result['scenarios']! as List).cast<Map<String, Object?>>();
    final single = scenarios.length == 1;
    final out =
        StringBuffer()..writeln(
          'Lab: the draft'
          '${overrides.isEmpty ? '' : ' (${overrides.length} override key(s))'}'
          ' on $baseLabel.',
        );
    for (final s in scenarios) {
      out
        ..writeln()
        ..writeln('${s['id']}: ${s['title']}')
        ..writeln(
          _formatLabRun(s['draft']! as Map<String, Object?>, items: single),
        );
      if (s['changed'] == true) {
        out
          ..writeln(' published instead:')
          ..writeln(_formatLabRun(s['published']! as Map<String, Object?>));
      } else if (compare) {
        out.writeln('  same as published');
      }
    }
    return out.toString().trimRight();
  }

  Future<String> trySettings(Map<String, Object?> a) {
    final stop = _bool(a, 'stop');
    final overrides = _objectArg(a, 'overrides');
    if (stop == overrides.isNotEmpty) {
      throw LogspyException('Pass "overrides" to try, or "stop": true.');
    }
    return _control(
      a,
      trySettingsCommand(stop ? null : draftSettings(overrides)),
    );
  }

  Future<String> updateSettings(Map<String, Object?> a) async {
    final overrides = _objectArg(a, 'overrides', need: true);
    final project = _str(a, 'project').trim();
    final note = _str(a, 'note').trim();
    // Validate before touching the server so bad keys fail fast.
    applyOverridesMap(defaultSettingsMap(), overrides);

    final current = await api.getSettings();
    final version = current['version'] is int ? current['version'] as int : 0;
    final rawGlobal =
        current['settings'] is Map
            ? (current['settings'] as Map).cast<String, Object?>()
            : const <String, Object?>{};
    final rawProjects =
        current['projects'] is Map
            ? deepCopySettings(
              (current['projects'] as Map).cast<String, Object?>(),
            )
            : <String, Object?>{};

    var nextGlobal = keepSettings(rawGlobal);
    List<SettingDiffEntry> changes;
    if (project.isNotEmpty) {
      final existing =
          rawProjects[project] is Map
              ? (rawProjects[project] as Map).cast<String, Object?>()
              : const <String, Object?>{};
      final updated = patchSettings(existing, overrides);
      changes = diffSettings(existing, updated);
      rawProjects[project] = updated;
    } else {
      final updated = patchSettings(nextGlobal, overrides);
      changes = diffSettings(nextGlobal, updated);
      nextGlobal = updated;
    }
    if (changes.isEmpty) {
      return 'No settings changed (still at version $version).';
    }
    dropUnsupportedReports(current, nextGlobal, rawProjects);
    final saved = await api.saveSettings(
      version: version,
      settings: nextGlobal,
      projects: rawProjects,
      note: note.isEmpty ? null : note,
    );
    final scope = project.isEmpty ? 'global' : 'project:$project';
    final out =
        StringBuffer()
          ..writeln('Saved $scope settings: v$version -> v${saved['version']}.')
          ..writeln('Changed ${changes.length} setting(s):');
    for (final c in changes) {
      out.writeln(
        '  ${c.key}: ${oneLine(formatSettingValue(c.before))} -> '
        '${oneLine(formatSettingValue(c.after))}',
      );
    }
    out.write(
      'Connected devices get it now, others when they next connect or start.',
    );
    return out.toString();
  }

  Future<String> pushSettings(Map<String, Object?> a) =>
      _control(a, '/settings reload');

  Future<String> takeScreenshot(Map<String, Object?> a) =>
      _control(a, '/screenshot');

  Future<String> diffRequests(Map<String, Object?> a) async {
    final idA = _str(a, 'id_a', need: true);
    final idB = _str(a, 'id_b', need: true);
    final s = await sessions.session(_str(a, 'address', need: true));
    final all = _requests(s);
    final reqA = _oneRequest(all, idA);
    final reqB = _oneRequest(all, idB);

    final out =
        StringBuffer()
          ..writeln('Diff between ${reqA['id']} (A) and ${reqB['id']} (B):');
    void field(String label, Object? va, Object? vb) {
      final sa = '${va ?? '-'}';
      final sb = '${vb ?? '-'}';
      if (sa == sb) {
        out.writeln('  $label: $sa (same)');
      } else {
        out
          ..writeln('  - $label (A): ${truncate(sa, 2000)}')
          ..writeln('  + $label (B): ${truncate(sb, 2000)}');
      }
    }

    field('method', reqA['method'], reqB['method']);
    field('url', reqA['url'], reqB['url']);
    field('status', reqA['status'], reqB['status']);
    field('durationMs', reqA['costTime'], reqB['costTime']);
    field(
      'requestHeaders',
      jsonEncode(reqA['requestHeader']),
      jsonEncode(reqB['requestHeader']),
    );
    field(
      'responseHeaders',
      jsonEncode(reqA['responseHeader']),
      jsonEncode(reqB['responseHeader']),
    );
    field('requestBody', reqA['requestPayload'], reqB['requestPayload']);
    field('responseBody', reqA['response'], reqB['response']);
    return wrapDeviceData(out.toString().trimRight());
  }
}
