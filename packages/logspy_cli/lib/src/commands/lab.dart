import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:logspy_mcp/client.dart';

import '../base.dart';
import '../render.dart';
import 'settings.dart';
import 'system.dart';

Map<String, String> _parseHeaders(List<String> rawHeaders) {
  final out = <String, String>{};
  for (final raw in rawHeaders) {
    final colon = raw.indexOf(':');
    if (colon <= 0) {
      throw LogspyException(
        'Expected "Name: Value" for --header, got "${oneLine(raw)}".',
      );
    }
    final name = raw.substring(0, colon).trim();
    final value = raw.substring(colon + 1).trim();
    out[name] = value;
  }
  return out;
}

class LabRunCommand extends LogspyCommand {
  LabRunCommand(super.cli) {
    argParser
      ..addOption(
        'scenario',
        help: '${labScenarios.map((s) => s.id).join(', ')} or "all".',
      )
      ..addOption(
        'settings',
        aliases: ['draft'],
        help: 'JSON file of draft settings.',
      )
      ..addMultiOption(
        'set',
        help: 'Draft setting as key=value. Repeatable.',
        splitCommas: false,
      )
      ..addOption(
        'app',
        help: "JSON file of the app's own limits, by LogSpyCapture field name.",
      )
      ..addOption(
        'project',
        help: 'Start from what devices of this project get.',
      )
      ..addOption('text', help: 'Your own console line.')
      ..addOption('url', help: 'Your own request: URL.')
      ..addOption('method', help: 'Your own request: method.')
      ..addOption('body', help: 'Your own request: body.')
      ..addMultiOption(
        'header',
        help: 'Your own request: "Name: Value". Repeatable.',
        splitCommas: false,
      )
      ..addMultiOption(
        'secret',
        help: 'A value of your own data that must not be sent. Repeatable.',
        splitCommas: false,
      )
      ..addFlag(
        'compare',
        negatable: false,
        help: 'Compare with the server settings (defaults with --offline).',
      )
      ..addFlag(
        'offline',
        negatable: false,
        help: 'Start from the app defaults without contacting a server.',
      );
    addJson();
  }

  @override
  String get name => 'run';

  @override
  List<String> get aliases => const ['simulate'];

  @override
  List<Positional> get positionals => const [
    Positional(
      'scenario',
      'A built-in scenario, same as --scenario.',
      required: false,
    ),
  ];

  @override
  String get description =>
      'Show what a device would send under draft settings. Exit 1 when a '
      'secret is visible, 2 on an error.';

  @override
  List<int> get exitCodes => const [0, 1, 2, 64];

  Map<String, Object?> _appLimits(String path) {
    final file = File(
      File(path).isAbsolute ? path : '${cli.io.workingDirectory}/$path',
    );
    try {
      return (jsonDecode(file.readAsStringSync()) as Map)
          .cast<String, Object?>();
    } on Object {
      throw LogspyException('Cannot read a JSON object from ${file.path}.');
    }
  }

  // 1 is taken by a visible secret, so every error is 2.
  bool _hasProject(String path, String project) {
    final file = File(
      File(path).isAbsolute ? path : '${cli.io.workingDirectory}/$path',
    );
    final doc = jsonDecode(file.readAsStringSync());
    final projects = doc is Map ? doc['projects'] : null;
    return projects is Map && projects[project] is Map;
  }

  @override
  Future<int> execute() async {
    try {
      return await _lab();
    } on UsageException {
      rethrow;
    } on LogspyException catch (e) {
      cli.note(e.message);
      return 2;
    } on Object catch (e) {
      cli.note('Unexpected error: $e');
      return 2;
    }
  }

  Future<int> _lab() async {
    final named = option('scenario')?.trim() ?? '';
    final plain = values.isEmpty ? '' : values.first.trim();
    if (named.isNotEmpty && plain.isNotEmpty && named != plain) {
      usageException('Name one scenario: "$plain" or "$named".');
    }
    final scenario = named.isEmpty ? plain : named;
    final draftPath = option('settings');
    final appPath = option('app');
    final text = option('text');
    final url = option('url');
    final method = option('method');
    final body = option('body');
    final headerArgs = argResults!.multiOption('header');
    final secrets = argResults!.multiOption('secret');
    final compare = flag('compare');
    final offline = flag('offline');

    final isRequest =
        url != null || method != null || body != null || headerArgs.isNotEmpty;
    final isCustom = text != null || isRequest;
    if (isCustom && scenario.isNotEmpty) {
      usageException(
        'Pass either a scenario or your own data '
        '(--text, --url, --method, --body, --header), not both.',
      );
    }
    if (text != null && isRequest) {
      usageException('Pass --text or a request, not both.');
    }
    if (secrets.isNotEmpty && !isCustom) {
      usageException('--secret goes with your own data.');
    }

    final asked = option('project')?.trim() ?? '';
    final project = asked.isEmpty ? null : asked;
    final server = offline ? null : cli.resolveServer().server;
    final hasServer = server != null && server.isNotEmpty;

    final overrides = <String, Object?>{};
    var fileHasProject = false;
    if (draftPath != null && draftPath.isNotEmpty) {
      overrides.addAll(
        loadSettingsOverridesFile(
          cli,
          draftPath,
          project: project,
          joined: true,
        ),
      );
      fileHasProject = project != null && _hasProject(draftPath, project);
    }
    if (project != null && !hasServer && !fileHasProject) {
      usageException(
        '--project needs a server, or a --settings export that holds that '
        'project.',
      );
    }
    for (final raw in argResults!.multiOption('set')) {
      final (k, v) = parseKeyValue(raw);
      overrides[k] = v;
    }

    Map<String, Object?> base = const {};
    var baseLabel = 'app defaults';
    if (hasServer) {
      final doc = await cli.client.settings(project: project);
      if (doc['settings'] is Map) {
        base = (doc['settings'] as Map).cast<String, Object?>();
      }
      baseLabel =
          'server settings v${doc['version'] ?? 0}'
          '${project == null ? '' : ' for project $project'}';
    } else if (compare && !offline) {
      usageException(
        'No server configured for --compare. Pass --server, run '
        '`logspy use`, or add --offline to compare against defaults.',
      );
    }

    final Map<String, Object?> result;
    try {
      result = runLab({
        'draft': overrides.isEmpty ? base : patchSettings(base, overrides),
        if (compare) 'published': base,
        if (appPath != null) 'app': _appLimits(appPath),
        if (scenario.isNotEmpty && scenario != 'all') 'scenarios': [scenario],
        if (isCustom)
          'custom': {
            if (text != null) ...{
              'type': 'console',
              'line': text,
            } else ...{
              'type': 'request',
              'method': method ?? (body == null ? 'GET' : 'POST'),
              'url': url ?? 'https://example.test/',
              'headers': _parseHeaders(headerArgs),
              'body': body ?? '',
            },
            'secrets': secrets,
          },
      });
    } on LabException catch (e) {
      throw LogspyException(e.message);
    }
    final results = (result['scenarios']! as List).cast<Map<String, Object?>>();

    List<String> visible(Map<String, Object?> run) => [
      for (final s in (run['secrets']! as List).cast<Map<String, Object?>>())
        if (s['status'] == labVisible) '${s['label']}',
    ];
    Map<String, Object?> draftOf(Map<String, Object?> r) =>
        r['draft']! as Map<String, Object?>;
    final leaks = results.fold(0, (n, r) => n + visible(draftOf(r)).length);
    final code = leaks == 0 ? 0 : 1;

    if (asJson) {
      cli.json({
        'base': baseLabel,
        'compared': compare,
        'visible': leaks,
        'results': results,
      });
      return code;
    }

    cli.line(
      'Ran ${results.length} scenario(s) on $baseLabel'
      '${overrides.isEmpty ? '' : ' with ${overrides.length} override(s)'}.',
    );
    cli.line();
    printTable(
      cli,
      [
        'SCENARIO',
        'SENT',
        'DROPPED',
        'CUT',
        'BYTES',
        'VISIBLE',
        if (compare) 'PUBLISHED',
      ],
      [
        for (final r in results)
          [
            '${r['id']}',
            '${draftOf(r)['sent']}',
            '${draftOf(r)['dropped']}',
            '${draftOf(r)['cut']}',
            '${draftOf(r)['bytesBefore']}->${draftOf(r)['bytesAfter']}',
            '${visible(draftOf(r)).length}',
            if (compare) _published(r, visible),
          ],
      ],
    );

    for (final r in results) {
      final run = draftOf(r);
      final shown = visible(run);
      if (shown.isNotEmpty) {
        cli.line('\nVisible (${r['id']}): ${shown.join(', ')}');
      }
      final items = (run['items']! as List).cast<Map<String, Object?>>();
      for (final item in items) {
        final why = item['reason'] ?? item['cut'];
        if (why == null) continue;
        cli.line(
          '  ${item['state'] == 'sent' ? 'cut' : 'dropped'} (${r['id']}): '
          '${oneLine('${item['title']}')} x${item['count']}, $why',
        );
      }
      for (final note in run['notes']! as List) {
        cli.line('  note (${r['id']}): $note');
      }
      if (results.length == 1) {
        cli.line('\nSent (${r['id']}):', '1');
        for (final item in items) {
          if (item['state'] == 'sent') {
            cli.line(truncate('${item['sent']}', 1500));
          }
        }
      }
    }
    return code;
  }

  static String _published(
    Map<String, Object?> result,
    List<String> Function(Map<String, Object?>) visible,
  ) {
    if (result['changed'] != true) return 'same';
    final run = result['published']! as Map<String, Object?>;
    return '${run['sent']} sent, ${run['cut']} cut, '
        '${visible(run).length} visible';
  }
}

class LabOpenCommand extends LogspyCommand {
  LabOpenCommand(super.cli) {
    argParser.addFlag(
      'print',
      negatable: false,
      help: 'Only print the address.',
    );
  }

  @override
  String get name => 'open';

  @override
  String get description => 'Open the LOGSPY Lab page in a browser.';

  @override
  Future<int> execute() async {
    final url = '${cli.client.labUrl()}';
    cli.line(url);
    if (flag('print')) return 0;
    return openUrlInBrowser(cli, url);
  }
}
