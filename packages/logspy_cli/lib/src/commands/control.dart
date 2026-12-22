import 'package:logspy_mcp/client.dart';

import '../base.dart';

const _device = Positional(
  'device',
  'Address, unique address prefix, user id or title.',
);

/// Sends one command and prints the reply. Returns the exit code.
Future<(Map<String, Object?>, int)> _send(
  Cli cli,
  LogspyDevice d,
  String text,
) async {
  var code = 0;
  String reply;
  try {
    final r = await cli.client.sendCommand(d.address, text);
    reply = r.text;
    if (!r.ok) code = 1;
  } on LogspyTimeoutException catch (e) {
    reply = e.message;
    code = 3;
  } on LogspyException catch (e) {
    reply = e.message;
    code = 1;
  }
  return (
    {
      'address': d.address,
      'title': d.title,
      'ok': code == 0,
      'reply': redact(reply),
    },
    code,
  );
}

/// Prints a command result: good replies on stdout, failures on stderr.
void _report(Cli cli, Map<String, Object?> result, {bool named = false}) {
  final text =
      named
          ? '${oneLine('${result['title']}')} (${oneLine('${result['address']}')}): '
              '${result['reply']}'
          : '${result['reply']}';
  if (result['ok'] == true) {
    cli.line(text);
  } else {
    cli.note(text);
  }
}

class TrackCommand extends LogspyCommand {
  TrackCommand(super.cli) {
    argParser
      ..addFlag(
        'all',
        negatable: false,
        help: 'Every connected device that can be controlled.',
      )
      ..addFlag(
        'yes',
        abbr: 'y',
        negatable: false,
        help: 'Do not ask before changing more than one device.',
      );
    addJson();
  }

  @override
  String get name => 'track';

  @override
  String get description => 'Start or stop capture on devices.';

  @override
  List<Positional> get positionals => const [
    Positional('state', 'Capture on or off.', allowed: ['on', 'off']),
    Positional(
      'device',
      'Devices, unless --all.',
      required: false,
      variadic: true,
    ),
  ];

  @override
  List<int> get exitCodes => const [0, 1, 2, 3, 64];

  @override
  Future<int> execute() async {
    final state = values.first;
    final names = values.sublist(1);
    final all = flag('all');
    if (all == names.isNotEmpty) {
      usageException('Name devices or pass --all, not both or neither.');
    }
    final targets = <String, LogspyDevice>{};
    if (all) {
      for (final d in await cli.client.devices()) {
        if (!d.connected) continue;
        switch (d.remoteControl) {
          case RemoteControl.on:
            targets[d.address] = d;
          case RemoteControl.off:
            cli.note('Skipping ${d.label}: $remoteControlOffMessage');
          case RemoteControl.unsupported:
            cli.note('Skipping ${d.label}: $oldSdkMessage');
        }
      }
      if (targets.isEmpty) {
        cli.note('No device to change.');
        if (asJson) cli.json(const <Object>[]);
        return 0;
      }
    } else {
      // Resolve them all first, so a typo changes nothing.
      for (final n in names) {
        final d = await cli.client.device(n);
        targets[d.address] = d;
      }
    }
    if (targets.length > 1 &&
        !flag('yes') &&
        !cli.confirm('Turn tracking $state on ${targets.length} devices?')) {
      cli.note('Nothing changed.');
      return 1;
    }
    final results = <Map<String, Object?>>[];
    var code = 0;
    for (final d in targets.values) {
      final (result, c) = await _send(cli, d, '/tracking $state');
      results.add(result);
      if (c != 0 && code != 1) code = c;
      if (!asJson) _report(cli, result, named: true);
    }
    if (asJson) cli.json(results);
    return code;
  }
}

/// A command that sends one `/` command to one device.
abstract class _OneDeviceCommand extends LogspyCommand {
  _OneDeviceCommand(super.cli) {
    addJson();
  }

  @override
  List<Positional> get positionals => const [_device];

  @override
  List<int> get exitCodes => const [0, 1, 2, 3, 64];

  Future<int> send(String text) async {
    final d = await cli.client.device(values.first);
    final (result, code) = await _send(cli, d, text);
    if (asJson) {
      cli.json(result);
    } else {
      _report(cli, result);
    }
    return code;
  }
}

class RecordStartCommand extends _OneDeviceCommand {
  RecordStartCommand(super.cli);

  @override
  String get name => 'start';

  @override
  String get description => 'Start a recording (turns tracking on).';

  @override
  Future<int> execute() => send('/record start');
}

class RecordSaveCommand extends _OneDeviceCommand {
  RecordSaveCommand(super.cli) {
    argParser.addOption('note', abbr: 'm', help: 'What to look for. Required.');
  }

  @override
  String get name => 'save';

  @override
  String get description => 'Upload the recording with a note and end it.';

  @override
  Future<int> execute() {
    final note = oneLine(option('note') ?? '').trim();
    if (note.isEmpty) usageException('--note is required.');
    return send('/record save $note');
  }
}

class RecordCancelCommand extends _OneDeviceCommand {
  RecordCancelCommand(super.cli);

  @override
  String get name => 'cancel';

  @override
  String get description => 'End the recording without uploading it.';

  @override
  Future<int> execute() => send('/record cancel');
}

class ActionsCommand extends LogspyCommand {
  ActionsCommand(super.cli) {
    addJson();
  }

  @override
  String get name => 'actions';

  @override
  String get description => 'List the actions the app registered.';

  @override
  List<Positional> get positionals => const [_device];

  @override
  List<int> get exitCodes => const [0, 1, 2, 64];

  @override
  Future<int> execute() async {
    final d = await cli.client.device(values.first);
    switch (d.remoteControl) {
      case RemoteControl.off:
        cli.note('$remoteControlOffMessage Its actions cannot be run.');
        return 1;
      case RemoteControl.unsupported:
        cli.note(oldSdkMessage);
        return 1;
      case RemoteControl.on:
    }
    if (asJson) {
      cli.json(d.actions);
    } else if (d.actions.isEmpty) {
      cli.note('The app registered no actions.');
    } else {
      for (final a in d.actions) {
        cli.line(oneLine(a));
      }
    }
    return 0;
  }
}

class RunCommand extends _OneDeviceCommand {
  RunCommand(super.cli);

  @override
  String get name => 'run';

  @override
  String get description => 'Run an action the app registered.';

  @override
  List<Positional> get positionals => const [
    _device,
    Positional('action', 'Action name. Case does not matter.', variadic: true),
  ];

  @override
  Future<int> execute() async {
    final action = oneLine(values.sublist(1).join(' ')).trim();
    final d = await cli.client.device(values.first);
    final (result, code) = await _send(cli, d, '/run $action');
    // The tag holds at most 20 names, so only a shorter list is complete.
    final unknown =
        code == 1 &&
        d.actions.isNotEmpty &&
        d.actions.length < 20 &&
        !d.actions.any((a) => a.toLowerCase() == action.toLowerCase());
    if (asJson) {
      cli.json(result);
    } else {
      _report(cli, result);
    }
    return unknown ? 2 : code;
  }
}
