import 'dart:async';
import 'dart:convert';

import 'package:logspy_mcp/client.dart';

import '../base.dart';
import '../render.dart';

const _levels = ['error', 'warn', 'info', 'log', 'debug'];

const _device = Positional(
  'device',
  'Address, unique address prefix, user id or title.',
);

/// Says on stderr why a device may show nothing.
void _explain(Cli cli, LogspyDevice d) {
  if (!d.connected) cli.note('The device is offline.');
  if (d.tracking == false) {
    cli.note(
      'Tracking is off, so the device sends nothing. '
      'Turn it on with `logspy track on ${oneLine(d.address)}`.',
    );
  }
}

/// A command about one device.
abstract class DeviceCommand extends LogspyCommand {
  DeviceCommand(super.cli, {bool json = true}) {
    if (json) addJson();
  }

  @override
  List<Positional> get positionals => const [_device];

  @override
  List<int> get exitCodes => const [0, 1, 2, 64];

  Future<(LogspyDevice, DeviceSession)> open() async {
    final device = await cli.client.device(values.first);
    final session = await cli.client.connect(device.address);
    _explain(cli, device);
    return (device, session);
  }

  /// Keeps the command running until Ctrl+C or a lost connection.
  Future<int> follow(DeviceSession session, Future<void> interrupted) async {
    var lost = false;
    await Future.any([interrupted, session.done.then((_) => lost = true)]);
    if (lost) {
      cli.note('Lost the connection to the server.');
      return 1;
    }
    return 0;
  }
}

List<T> _tail<T>(List<T> list, int n) =>
    list.length <= n ? list : list.sublist(list.length - n);

class DevicesCommand extends LogspyCommand {
  DevicesCommand(super.cli) {
    argParser
      ..addOption('project', help: 'Only this project.')
      ..addOption('user', help: 'Only this user id.')
      ..addOption(
        'tracking',
        allowed: ['on', 'off'],
        help: 'Only devices with tracking on or off.',
      )
      ..addFlag(
        'recording',
        negatable: false,
        help: 'Only devices that are recording.',
      )
      ..addFlag(
        'watch',
        abbr: 'w',
        negatable: false,
        help: 'Keep running and print what changes.',
      )
      ..addOption(
        'interval',
        defaultsTo: '2',
        help: 'Seconds between checks with --watch.',
      );
    addJson(
      'Print JSON: an array, or with --watch one object per line with an '
      '"event" field.',
    );
  }

  @override
  String get name => 'devices';

  @override
  String get description => 'List the devices on the server.';

  Future<List<LogspyDevice>> _list() {
    final tracking = option('tracking');
    return cli.client.devices(
      project: option('project'),
      user: option('user'),
      tracking: tracking == null ? null : tracking == 'on',
      recording: flag('recording') ? true : null,
    );
  }

  List<String> _row(LogspyDevice d, List<LogspyDevice> all) {
    // The shortest prefix that still names the device, at least 8 long.
    var n = d.address.length < 8 ? d.address.length : 8;
    while (n < d.address.length &&
        all.any(
          (o) =>
              o.address != d.address &&
              o.address.startsWith(d.address.substring(0, n)),
        )) {
      n++;
    }
    return [
      d.address.substring(0, n),
      d.title.isEmpty ? d.name : d.title,
      d.project,
      d.os,
      d.user ?? '-',
      switch (d.remoteControl) {
        RemoteControl.on => d.tracking! ? 'on' : 'off',
        RemoteControl.off => 'no remote',
        RemoteControl.unsupported => 'old sdk',
      },
      d.recordingSince != null ? 'yes' : (d.controllable ? '-' : '?'),
      d.connected ? 'yes' : 'no',
    ];
  }

  static const _header = [
    'DEVICE',
    'TITLE',
    'PROJECT',
    'OS',
    'USER',
    'TRACKING',
    'REC',
    'ONLINE',
  ];

  void _print(List<LogspyDevice> devices) {
    if (devices.isEmpty) return cli.note('No devices match.');
    printTable(cli, _header, [for (final d in devices) _row(d, devices)]);
    if (devices.any((d) => d.remoteControl == RemoteControl.off)) {
      cli.note('no remote: the app turned remote control off.');
    }
    if (devices.any((d) => d.remoteControl == RemoteControl.unsupported)) {
      cli.note('old sdk: update logspy in the app to control it.');
    }
  }

  @override
  Future<int> execute() async {
    if (flag('watch')) return _watch(Duration(seconds: number('interval')));
    final devices = await _list();
    if (asJson) {
      cli.json([for (final d in devices) d.toJson()]);
    } else {
      _print(devices);
    }
    return 0;
  }

  Future<int> _watch(Duration every) async {
    final stop = Completer<void>();
    unawaited(cli.io.interrupted().then((_) => stop.complete()));
    var seen = <String, String>{};
    var first = true;
    while (!stop.isCompleted) {
      try {
        final devices = await _list();
        final next = <String, String>{};
        final changed = <(String, LogspyDevice)>[];
        for (final d in devices) {
          // lastActive moves all the time and is not a change.
          final key = jsonEncode(d.toJson()..remove('lastActive'));
          next[d.address] = key;
          if (!seen.containsKey(d.address)) {
            changed.add(('joined', d));
          } else if (seen[d.address] != key) {
            changed.add(('changed', d));
          }
        }
        final left = seen.keys.where((a) => !next.containsKey(a)).toList();
        seen = next;
        if (first && !asJson) {
          _print(devices);
        } else {
          for (final (event, d) in changed) {
            if (asJson) {
              cli.json({'event': event, ...d.toJson()});
            } else {
              final r = _row(d, devices);
              cli.line(
                oneLine(
                  '$event ${r[0]} ${r[1]}: user ${r[4]}, tracking ${r[5]}, '
                  'recording ${r[6]}, online ${r[7]}',
                ),
              );
            }
          }
        }
        for (final address in left) {
          if (asJson) {
            cli.json({'event': 'left', 'address': address});
          } else {
            cli.line(oneLine('left $address'));
          }
        }
        first = false;
      } on LogspyException catch (e) {
        if (first) rethrow;
        cli.note(e.message);
      }
      await Future.any([stop.future, Future<void>.delayed(every)]);
    }
    return 0;
  }
}

class LogsCommand extends DeviceCommand {
  LogsCommand(super.cli) {
    argParser
      ..addFlag(
        'follow',
        abbr: 'f',
        negatable: false,
        help: 'Keep printing new lines.',
      )
      ..addOption('level', allowed: _levels, help: 'Only this level.')
      ..addOption('search', help: 'Only lines holding this text.')
      ..addOption('limit', defaultsTo: '50', help: 'Lines of history.');
  }

  @override
  String get name => 'logs';

  @override
  String get description => 'Show the console lines of a device.';

  bool _wanted(Map<String, Object?> item) {
    final level = option('level');
    if (level != null && item['logType'] != level) return false;
    final search = option('search')?.toLowerCase();
    return search == null ||
        consoleDisplay(item).toLowerCase().contains(search);
  }

  void _show(List<Map<String, Object?>> items) {
    if (asJson && !flag('follow')) {
      return cli.json([for (final i in items) consoleJson(i)]);
    }
    for (final item in items) {
      printConsole(cli, item, json: asJson);
    }
  }

  @override
  Future<int> execute() async {
    final limit = number('limit');
    final following = flag('follow');
    final interrupted = following ? cli.io.interrupted() : null;
    final (_, session) = await open();
    // Subscribe and take the history in one turn, so no line is lost.
    final sub =
        following
            ? session.events.listen((e) {
              if (e.kind == LogspyEventKind.console && _wanted(e.data)) {
                printConsole(cli, e.data, json: asJson);
              }
            })
            : null;
    _show(_tail(session.console.where(_wanted).toList(), limit));
    if (!following) return 0;
    final code = await follow(session, interrupted!);
    unawaited(sub!.cancel());
    return code;
  }
}

class ErrorsCommand extends DeviceCommand {
  ErrorsCommand(super.cli) {
    argParser.addOption('limit', defaultsTo: '20', help: 'Errors to show.');
  }

  @override
  String get name => 'errors';

  @override
  String get description => 'Show the errors of a device, with stacks.';

  @override
  Future<int> execute() async {
    final limit = number('limit');
    final (_, session) = await open();
    final errors = _tail(
      session.stepsAndErrors.where((c) => c['logType'] == 'error').toList(),
      limit,
    );
    if (asJson) {
      cli.json([for (final e in errors) consoleJson(e)]);
    } else if (errors.isEmpty) {
      cli.note('No errors.');
    } else {
      for (final e in errors) {
        printConsole(cli, e, json: false);
        if (e['url'] != null) cli.line(oneLine('    route: ${e['url']}'));
      }
    }
    return 0;
  }
}

class NetworkCommand extends DeviceCommand {
  NetworkCommand(super.cli) {
    argParser
      ..addFlag(
        'failed',
        negatable: false,
        help:
            'Only failed requests: no answer, status 400 and up, or a '
            'WebSocket that was not closed normally.',
      )
      ..addOption('search', help: 'Only requests whose method or URL holds it.')
      ..addFlag(
        'follow',
        abbr: 'f',
        negatable: false,
        help: 'Keep printing requests as they finish.',
      )
      ..addOption('limit', defaultsTo: '50', help: 'Requests of history.');
  }

  @override
  String get name => 'network';

  @override
  String get description => 'List the requests of a device.';

  bool _wanted(Map<String, Object?> r) {
    if (flag('failed') && !isFailed(r)) return false;
    final search = option('search')?.toLowerCase();
    return search == null ||
        '${r['method']} ${r['url']}'.toLowerCase().contains(search);
  }

  @override
  Future<int> execute() async {
    final limit = number('limit');
    final following = flag('follow');
    final interrupted = following ? cli.io.interrupted() : null;
    final (_, session) = await open();
    final printed = <String>{};
    void once(Map<String, Object?> r) {
      if (isFinished(r) && _wanted(r) && printed.add('${r['id']}')) {
        printRequest(cli, r, json: asJson);
      }
    }

    final sub =
        following
            ? session.events.listen((e) {
              if (e.kind == LogspyEventKind.network) once(e.data);
            })
            : null;
    final history = _tail(session.requests.where(_wanted).toList(), limit);
    if (following) {
      history.forEach(once);
      final code = await follow(session, interrupted!);
      unawaited(sub!.cancel());
      return code;
    }
    if (asJson) {
      cli.json([for (final r in history) requestJson(r)]);
    } else if (history.isEmpty) {
      cli.note('No requests.');
    } else {
      for (final r in history) {
        printRequest(cli, r, json: false);
      }
    }
    return 0;
  }
}

class RequestCommand extends DeviceCommand {
  RequestCommand(super.cli) {
    argParser.addFlag(
      'curl',
      negatable: false,
      help: 'Print only the cURL command.',
    );
  }

  @override
  String get name => 'request';

  @override
  String get description => 'Show one request with headers and bodies.';

  @override
  List<Positional> get positionals => const [
    _device,
    Positional('id', 'Request id, or its start, from `logspy network`.'),
  ];

  @override
  Future<int> execute() async {
    final (_, session) = await open();
    final id = values[1];
    final all = session.requests;
    var hits = all.where((r) => '${r['id']}' == id).toList();
    if (hits.isEmpty) {
      hits = all.where((r) => '${r['id']}'.startsWith(id)).toList();
    }
    if (hits.length != 1) {
      throw LogspyNotFoundException(
        hits.isEmpty
            ? 'No request with id "${oneLine(id)}".'
            : '"${oneLine(id)}" matches ${hits.length} requests:',
        [for (final r in hits) '  ${oneLine('${r['id']}')}'].join('\n'),
      );
    }
    if (asJson) {
      final view = requestDetailJson(hits.first);
      cli.json(flag('curl') ? {'curl': view['curl']} : view);
    } else if (flag('curl')) {
      cli.line(curlFor(hits.first));
    } else {
      cli.line(describeRequest(hits.first));
    }
    return 0;
  }
}

class RoutesCommand extends DeviceCommand {
  RoutesCommand(super.cli) {
    argParser.addOption('limit', defaultsTo: '50', help: 'Steps to show.');
  }

  @override
  String get name => 'routes';

  @override
  String get description => 'Show the screens a device went through.';

  @override
  Future<int> execute() async {
    final limit = number('limit');
    final (_, session) = await open();
    final steps = _tail(routeSteps(session.stepsAndErrors), limit);
    if (asJson) {
      cli.json(steps);
    } else if (steps.isEmpty) {
      cli.note('No navigation steps.');
    } else {
      for (final s in steps) {
        cli.line(
          oneLine(
            '${clock(s['time'])} ${s['operation']} ${s['kind']} '
            '"${s['name']}" ${s['address']}',
          ),
        );
      }
    }
    return 0;
  }
}

class StorageCommand extends DeviceCommand {
  StorageCommand(super.cli);

  @override
  String get name => 'storage';

  @override
  String get description => 'Show the app storage of a device.';

  @override
  Future<int> execute() async {
    final (_, session) = await open();
    final rows = [
      for (final e in session.storage.entries)
        for (final row in e.value)
          if (row is Map)
            {'type': e.key, 'name': '${row['name']}', 'value': row['value']},
    ];
    if (asJson) {
      cli.json(rows);
    } else if (rows.isEmpty) {
      cli.note('No storage entries.');
    } else {
      for (final r in rows) {
        cli.line(oneLine('${r['name']}: ${truncate('${r['value']}', 300)}'));
      }
    }
    return 0;
  }
}

class SystemCommand extends DeviceCommand {
  SystemCommand(super.cli);

  @override
  String get name => 'system';

  @override
  String get description => 'Show OS, app and screen details of a device.';

  @override
  Future<int> execute() async {
    final (_, session) = await open();
    if (asJson) {
      cli.json({'client': session.clientInfo, 'system': session.system});
      return 0;
    }
    if (session.clientInfo == null && session.system == null) {
      cli.note('No system data received.');
    }
    for (final part in [session.clientInfo, session.system]) {
      if (part == null) continue;
      for (final row in flatten(part)) {
        cli.line(oneLine(row));
      }
    }
    return 0;
  }
}

class StatusCommand extends DeviceCommand {
  StatusCommand(super.cli);

  @override
  String get name => 'status';

  @override
  String get description => 'Show tracking, recording, user and route.';

  @override
  List<int> get exitCodes => const [0, 1, 2, 64];

  @override
  Future<int> execute() async {
    final d = await cli.client.device(values.first);
    String? report;
    if (d.connected && d.remoteControl != RemoteControl.unsupported) {
      try {
        final reply = await cli.client.sendCommand(d.address, '/status');
        report = reply.text;
      } on LogspyException catch (e) {
        cli.note(e.message);
      }
    }
    if (asJson) {
      cli.json({...d.toJson(), 'report': report});
      return 0;
    }
    void row(String name, Object? value) {
      if (value == null || '$value'.isEmpty) return;
      cli.line(oneLine('  ${name.padRight(10)} $value'));
    }

    cli.line(oneLine(d.title.isEmpty ? d.name : d.title), '1');
    row('address', d.address);
    row('project', d.project);
    row('device', d.name);
    row('os', d.os);
    row('sdk', d.sdk);
    row('online', d.connected ? 'yes' : 'no');
    row('control', switch (d.remoteControl) {
      RemoteControl.on => 'available',
      RemoteControl.off => 'turned off by the app (remoteControl: false)',
      RemoteControl.unsupported => 'unsupported (older SDK, update logspy)',
    });
    row('tracking', d.controllable ? d.trackingLabel : 'unknown');
    row(
      'recording',
      d.recordingSince?.toLocal().toString() ??
          (d.controllable ? 'no' : 'unknown'),
    );
    row('user', d.user);
    row(
      'traits',
      d.traits.entries.map((e) => '${e.key}=${e.value}').join(', '),
    );
    row('actions', d.actions.join(', '));
    if (report != null) {
      cli.line('device says:');
      cli.line('    ${indented(report)}');
    }
    return 0;
  }
}

class WaitCommand extends DeviceCommand {
  WaitCommand(super.cli) {
    argParser
      ..addOption('log', help: 'A console line holding this text.')
      ..addOption(
        'request',
        help: 'A finished request whose method, URL or status holds this text.',
      )
      ..addFlag('error', negatable: false, help: 'Any console error.')
      ..addOption('route', help: 'A route whose name or path holds this text.')
      ..addOption(
        'timeout',
        defaultsTo: '60',
        help: 'How long to wait, in seconds, or like 90s, 5m.',
      );
  }

  @override
  String get name => 'wait';

  @override
  String get description =>
      'Wait until something happens: exit 0 when it does, 3 on timeout.';

  @override
  List<int> get exitCodes => const [0, 1, 2, 3, 64];

  Duration _timeout() {
    final m = RegExp(r'^(\d{1,6})([smh]?)$').firstMatch(option('timeout')!);
    final n = m == null ? 0 : int.parse(m[1]!);
    if (n < 1) usageException('--timeout must look like 30, 90s or 5m.');
    return Duration(
      seconds:
          n *
          switch (m![2]) {
            'm' => 60,
            'h' => 3600,
            _ => 1,
          },
    );
  }

  @override
  Future<int> execute() async {
    if (option('log') == null &&
        option('request') == null &&
        option('route') == null &&
        !flag('error')) {
      usageException('Give --log, --request, --error or --route.');
    }
    final condition = WaitCondition(
      log: option('log'),
      request: option('request'),
      error: flag('error'),
      route: option('route'),
    );
    final timeout = _timeout();
    final interrupted = cli.io.interrupted();
    final (_, session) = await open();
    final match = await waitForEvent(
      session,
      condition,
      timeout: timeout,
      cancel: interrupted,
    );
    if (match == null) {
      cli.note('Stopped before anything matched.');
      return 1;
    }
    final data = match.event.data;
    final network = match.event.kind == LogspyEventKind.network;
    if (asJson) {
      cli.json({
        'matched': match.matched,
        ...network ? requestJson(data) : consoleJson(data),
      });
    } else if (network) {
      printRequest(cli, data, json: false);
    } else {
      printConsole(cli, data, json: false);
    }
    return 0;
  }
}
