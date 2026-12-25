import 'dart:convert';
import 'dart:io';

import 'package:logspy_mcp/client.dart';

import '../base.dart';
import '../render.dart';
import 'read.dart';

const _fileId = Positional('fileId', 'From `logspy recordings list`.');

/// Resolves [path] against the working directory.
File _file(Cli cli, String path) {
  final f = File(path);
  return f.isAbsolute ? f : File('${cli.io.workingDirectory}/$path');
}

class RecordingsListCommand extends LogspyCommand {
  RecordingsListCommand(super.cli) {
    argParser.addOption('limit', defaultsTo: '20', help: 'How many.');
    addJson();
  }

  @override
  String get name => 'list';

  @override
  String get description => 'List the uploaded recordings, newest first.';

  @override
  Future<int> execute() async {
    final list = await cli.client.recordings(limit: number('limit'));
    if (asJson) {
      cli.json([for (final r in list) r.toJson()]);
    } else if (list.isEmpty) {
      cli.note('No recordings are uploaded.');
    } else {
      printTable(
        cli,
        ['FILEID', 'TITLE', 'APP', 'NOTE', 'DEVICE', 'CREATED'],
        [
          for (final r in list)
            [
              r.fileId,
              r.title,
              r.app,
              truncate(r.note, 60),
              r.device,
              r.createdAt ?? '-',
            ],
        ],
      );
    }
    return 0;
  }
}

class RecordingsShowCommand extends LogspyCommand {
  RecordingsShowCommand(super.cli) {
    argParser.addOption('limit', defaultsTo: '50', help: 'Items of each kind.');
    addJson();
  }

  @override
  String get name => 'show';

  @override
  String get description => 'Show what a recording holds.';

  @override
  List<Positional> get positionals => const [_fileId];

  @override
  List<int> get exitCodes => const [0, 1, 2, 64];

  @override
  Future<int> execute() async {
    final limit = number('limit');
    final rec = await cli.client.recording(values.first);
    List<T> tail<T>(List<T> l) =>
        l.length <= limit ? l : l.sublist(l.length - limit);
    if (asJson) {
      cli.json({
        'fileId': rec.fileId,
        'meta': rec.meta,
        'consoleCount': rec.console.length,
        'requestCount': rec.requests.length,
        'undecoded': rec.broken,
        'console': [for (final c in tail(rec.console)) consoleJson(c)],
        'requests': [for (final r in tail(rec.requests)) requestJson(r)],
        'routes': routeSteps(rec.console),
      });
      return 0;
    }
    for (final (label, value) in rec.facts) {
      cli.line(oneLine('$label: $value'));
    }
    cli.line(
      'console: ${rec.console.length} line(s), '
      'network: ${rec.requests.length} request(s)',
    );
    if (rec.broken > 0) {
      cli.note('${rec.broken} item(s) could not be decoded.');
    }
    if (rec.console.isNotEmpty) cli.line('\nConsole', '1');
    for (final c in tail(rec.console)) {
      printConsole(cli, c, json: false);
    }
    if (rec.requests.isNotEmpty) cli.line('\nNetwork', '1');
    for (final r in tail(rec.requests)) {
      printRequest(cli, r, json: false);
    }
    return 0;
  }
}

class RecordingsDownloadCommand extends LogspyCommand {
  RecordingsDownloadCommand(super.cli) {
    argParser
      ..addOption('out', abbr: 'o', help: 'File to write. Default <fileId>.')
      ..addFlag('force', negatable: false, help: 'Overwrite an existing file.');
    addJson();
  }

  @override
  String get name => 'download';

  @override
  String get description => 'Save a recording to a file the panel can read.';

  @override
  List<Positional> get positionals => const [_fileId];

  @override
  List<int> get exitCodes => const [0, 1, 2, 64];

  @override
  Future<int> execute() async {
    final id = values.first;
    // The id is not a path: keep it to a plain file name.
    var safe = id.replaceAll(RegExp(r'[^\w.\-]'), '_');
    safe = safe.replaceFirst(RegExp(r'^\.+'), '_');
    if (!safe.endsWith('.json')) safe = '$safe.json';
    final file = _file(cli, option('out') ?? safe);
    if (file.existsSync() && !flag('force')) {
      cli.note('${file.path} exists. Pass --force to overwrite it.');
      return 1;
    }
    final data = await cli.client.downloadRecording(id);
    final bytes = utf8.encode(jsonEncode(data));
    file.writeAsBytesSync(bytes);
    if (asJson) {
      cli.json({'fileId': id, 'path': file.path, 'bytes': bytes.length});
    } else {
      cli.line(oneLine(file.path));
    }
    return 0;
  }
}

class ReportCommand extends DeviceCommand {
  ReportCommand(super.cli) {
    argParser.addOption('out', abbr: 'o', help: 'Write to this file.');
  }

  @override
  String get name => 'report';

  @override
  String get description => 'Write a Markdown bug report about a device.';

  @override
  Future<int> execute() async {
    final (device, session) = await open();
    final markdown = sanitize(buildBugReport(device, session));
    String output;
    if (asJson) {
      List<T> tail<T>(List<T> l, int n) =>
          l.length <= n ? l : l.sublist(l.length - n);
      output = jsonEncode(
        sanitizeJson(
          _redacted({
            'device': device.toJson(),
            'errors': [
              for (final c in tail(
                session.stepsAndErrors
                    .where((c) => c['logType'] == 'error')
                    .toList(),
                5,
              ))
                consoleJson(c),
            ],
            'failedRequests': [
              for (final r in tail(
                session.requests.where(isFailed).toList(),
                5,
              ))
                requestDetailJson(r),
            ],
            'routes': tail(routeSteps(session.stepsAndErrors), 10),
            'markdown': markdown,
          }),
        ),
      );
    } else {
      output = markdown;
    }
    final out = option('out');
    if (out == null) {
      cli.io.out.writeln(output);
    } else {
      final file = _file(cli, out);
      file.writeAsStringSync('$output\n');
      cli.note('Wrote ${file.path}');
    }
    return 0;
  }
}

/// A report is meant to be shared: hide tokens in every string.
Object? _redacted(Object? value) => switch (value) {
  final String s => redact(s),
  final Map<Object?, Object?> m => {
    for (final e in m.entries) '${e.key}': _redacted(e.value),
  },
  final Iterable<Object?> l => [for (final v in l) _redacted(v)],
  _ => value,
};
