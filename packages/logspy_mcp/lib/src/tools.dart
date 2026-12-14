import 'dart:async';

import 'api.dart';
import 'format.dart';
import 'recording.dart';
import 'session.dart';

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

  // ---- list_devices

  static String osOf(String name) {
    final lower = name.toLowerCase();
    final m = RegExp(
      r'^(android|ios|macos|windows|linux)/([\w.\-]+)',
    ).firstMatch(lower);
    if (m != null) return '${m.group(1)} ${m.group(2)}';
    if (lower.contains('iphone') || lower.contains('ipad')) return 'ios';
    if (lower.contains('android')) return 'android';
    if (lower.contains('mac os') || lower.contains('macintosh')) return 'macos';
    if (lower.contains('windows')) return 'windows';
    if (lower.contains('linux')) return 'linux';
    return 'unknown';
  }

  static String sdkOf(String name) {
    final m = RegExp(r'logspy/([\w.\-+]+)').firstMatch(name.toLowerCase());
    return m != null ? 'logspy ${m.group(1)}' : 'browser';
  }

  Future<String> listDevices(Map<String, Object?> a) async {
    final rooms = await api.listRooms(project: _str(a, 'project'));
    if (rooms.isEmpty) {
      return 'No devices are connected to the server right now.';
    }
    final out = StringBuffer('${rooms.length} device(s):\n');
    for (final r in rooms) {
      final tags = r['tags'] is Map ? (r['tags'] as Map) : const {};
      final name = '${r['name'] ?? ''}';
      final device = '${tags['name'] ?? name}';
      final conns = r['connections'] is List ? r['connections'] as List : [];
      bool has(String id) => conns.any((c) => c is Map && c['userId'] == id);
      out
        ..writeln()
        ..writeln('address: ${r['address']}')
        ..writeln('  project: ${r['group'] ?? tags['group'] ?? ''}')
        ..writeln('  title: ${tags['title'] ?? ''}')
        ..writeln('  device: $device')
        ..writeln('  os: ${osOf(name.isEmpty ? device : name)}')
        ..writeln('  sdk: ${sdkOf('$name $device')}')
        ..writeln('  device connected: ${has('Client')}')
        ..writeln('  debugger connected: ${has('Debugger')}')
        ..writeln('  last active: ${r['activeAt'] ?? '-'}');
    }
    return out.toString().trimRight();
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
      final text = consoleText(item);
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
        '${truncate(consoleText(item), 8000)}$route',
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
    return 'Showing ${shown.length} of ${rows.length} $noun. $note$dev\n\n'
        '${shown.join(separator)}';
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

  Future<String> getRequest(Map<String, Object?> a) async {
    final id = _str(a, 'id', need: true);
    final s = await sessions.session(_str(a, 'address', need: true));
    final all = _requests(s);
    final exact = all.where((r) => '${r['id']}' == id).toList();
    final hits =
        exact.isNotEmpty
            ? exact
            : all.where((r) => '${r['id']}'.startsWith(id)).toList();
    if (hits.isEmpty) {
      throw LogspyException(
        'No request with id "$id" in the cache. Call '
        'read_network to list ids.',
      );
    }
    if (hits.length > 1) {
      throw LogspyException(
        '"$id" matches ${hits.length} requests. Use the '
        'full id.',
      );
    }
    return describeRequest(hits.first);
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
    final text = out.toString().trim();
    if (text.isEmpty) {
      return 'No system data received.'
          '${s.deviceOnline ? '' : ' The device is offline right now.'}';
    }
    return text;
  }

  // ---- recordings

  static String _tag(Map<String, Object?> log, List<String> keys) {
    final tags = log['tags'];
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

  Future<String> listRecordings(Map<String, Object?> a) async {
    final limit = _limit(a, fallback: 20);
    final logs = await api.listRecordings(size: limit);
    if (logs.isEmpty) return 'No recordings are uploaded.';
    final out = StringBuffer('${logs.length} recording(s), newest first:\n');
    for (final l in logs) {
      out
        ..writeln()
        ..writeln('fileId: ${l['fileId']}')
        ..writeln(
          '  title: ${_tag(l, ['title']).isEmpty ? l['name'] ?? '' : _tag(l, ['title'])}',
        )
        ..writeln('  note: ${_tag(l, ['remark'])}')
        ..writeln('  device: ${_tag(l, ['name', 'device', 'ua'])}')
        ..writeln('  created: ${l['createdAt'] ?? '-'}')
        ..writeln('  size: ${l['size'] ?? '-'} bytes');
    }
    return out.toString().trimRight();
  }

  Future<String> getRecording(Map<String, Object?> a) async {
    final fileId = _str(a, 'file_id', need: true);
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
    final items = decodeRecording(await api.downloadRecording(fileId));
    final meta =
        items.reversed
            .firstWhere(
              (i) => i.type == 'meta',
              orElse: () => RecordingItem('meta', 0, null),
            )
            .data;
    final console =
        items.where((i) => i.type == 'console' && i.data != null).toList();
    final byId = <String, Map<String, Object?>>{};
    for (final i in items.where((i) => i.type == 'network' && i.data != null)) {
      byId['${i.data!['id']}'] = i.data!;
    }
    final network =
        byId.values.toList()..sort(
          (x, y) => ((x['startTime'] as num?) ?? 0).compareTo(
            (y['startTime'] as num?) ?? 0,
          ),
        );
    final undecoded = items.where((i) => i.type != 'meta' && i.data == null);

    final out = StringBuffer('Recording $fileId\n');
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
    final errors = console.where((i) => i.data!['logType'] == 'error').length;
    final failed = network.where(isFailed).length;
    out.writeln('console: ${console.length} line(s), $errors error(s)');
    out.writeln('network: ${network.length} request(s), $failed failed');
    if (undecoded.isNotEmpty) {
      out.writeln('${undecoded.length} item(s) could not be decoded.');
    }
    if (types.contains('console') && console.isNotEmpty) {
      out.writeln(
        '\n## Console (last ${_tail(console, limit).length}, newest last)',
      );
      for (final i in _tail(console, limit)) {
        out.writeln(
          '${formatTime(i.timestamp)} '
          '${'${i.data!['logType'] ?? 'log'}'.toUpperCase()} '
          '${truncate(consoleText(i.data!), maxConsoleLine)}',
        );
      }
    }
    if (types.contains('network') && network.isNotEmpty) {
      out.writeln(
        '\n## Network (last ${_tail(network, limit).length}, oldest first)',
      );
      for (final r in _tail(network, limit)) {
        out.writeln(networkLine(r));
      }
    }
    return out.toString().trimRight();
  }
}
