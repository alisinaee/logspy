import 'dart:convert';
import 'dart:io';

import 'package:logspy_mcp/client.dart';

import '../base.dart';
import '../render.dart';

File _resolveFile(Cli cli, String path) {
  final f = File(path);
  return f.isAbsolute ? f : File('${cli.io.workingDirectory}/$path');
}

/// The keys of a whole settings document: the panel's Export JSON, or the
/// output of `settings get --json`.
const _documentKeys = {
  'schemaVersion',
  'version',
  'updatedAt',
  'note',
  'settings',
  'projects',
  'project',
  'editable',
  'historyCount',
};

/// Loads setting overrides from [path]: a flat or nested object of settings, or
/// a whole document. Of a document one part is taken and named on stderr: the
/// override of [project] when it has one (joined with the global settings when
/// [joined]), else its `settings`.
Map<String, Object?> loadSettingsOverridesFile(
  Cli cli,
  String path, {
  String? project,
  bool joined = false,
}) {
  final file = _resolveFile(cli, path);
  if (!file.existsSync()) {
    throw LogspyException('File not found: ${file.path}');
  }
  final rawText = file.readAsStringSync();
  final Object? decoded;
  try {
    decoded = jsonDecode(rawText);
  } on FormatException catch (e) {
    throw LogspyException('Invalid JSON in ${file.path}: ${e.message}');
  }
  if (decoded is! Map) {
    throw LogspyException('${file.path} must contain a JSON object.');
  }
  final map = decoded.cast<String, Object?>();
  final settings = map['settings'];
  if (settings is! Map || !map.keys.every(_documentKeys.contains)) return map;

  var result = settings.cast<String, Object?>();
  final projects =
      map['projects'] is Map
          ? (map['projects'] as Map).cast<String, Object?>()
          : const <String, Object?>{};
  final override = project == null ? null : projects[project];
  final String part;
  if (override is Map) {
    final own = override.cast<String, Object?>();
    result = joined ? mergeProjectSettings(result, own) : own;
    part =
        joined
            ? 'the global settings joined with project "$project"'
            : 'the override of project "$project"';
  } else if (map['project'] is String) {
    part = 'the settings of project "${map['project']}" (global and override)';
  } else {
    part = 'the global settings';
  }
  final unused = [
    for (final name in projects.keys)
      if (override is! Map || name != project) name,
  ]..sort();
  cli.note(
    'Using $part from ${file.path}.'
    '${unused.isEmpty ? '' : ' Its project overrides (${unused.join(', ')}) are not used.'}',
  );
  return result;
}

/// Parses one `key=value` assignment against the canonical settings schema.
(String, Object?) parseKeyValue(String raw) {
  final eq = raw.indexOf('=');
  if (eq <= 0) {
    throw LogspyException(
      'Expected key=value, got "${oneLine(raw)}". '
      'Example: privacy.maxBodyBytes=65536',
    );
  }
  final key = raw.substring(0, eq).trim();
  final value = raw.substring(eq + 1);
  return (key, parseSettingAssignment(key, value));
}

String _constraintsOf(LogSpySettingMeta meta) {
  final parts = <String>[
    if (meta.options.isNotEmpty) 'options: ${meta.options.join(', ')}',
    if (meta.min != null || meta.max != null)
      'range: ${meta.min ?? '-'}..${meta.max ?? '-'}',
    if (meta.maxItems != null) 'max items: ${meta.maxItems}',
    if (meta.maxLength != null) 'max length: ${meta.maxLength}',
  ];
  return parts.join('; ');
}

class SettingsGetCommand extends LogspyCommand {
  SettingsGetCommand(super.cli) {
    argParser
      ..addOption('project', help: 'Return merged settings for this project.')
      ..addOption('key', help: 'Show only this dotted setting key.')
      ..addFlag(
        'all',
        negatable: false,
        help: 'Include settings still at app defaults.',
      );
    addJson();
  }

  @override
  String get name => 'get';

  @override
  String get description => 'Read remote settings from the server.';

  @override
  Future<int> execute() async {
    final project = option('project')?.trim();
    final key = option('key')?.trim();
    if (key != null && key.isNotEmpty && lookupSettingMeta(key) == null) {
      throw LogspyException(
        'Unknown setting "$key". Run `logspy settings schema` to list valid '
        'keys.',
      );
    }
    final doc = await cli.client.settings(
      project: project == null || project.isEmpty ? null : project,
    );
    final rawSettings =
        doc['settings'] is Map
            ? (doc['settings'] as Map).cast<String, Object?>()
            : const <String, Object?>{};
    final normalized = normalizeSettingsMap(rawSettings);
    final projects =
        doc['projects'] is Map
            ? (doc['projects'] as Map).cast<String, Object?>()
            : const <String, Object?>{};

    if (key != null && key.isNotEmpty) {
      final meta = lookupSettingMeta(key)!;
      final value = getSettingPath(normalized, key);
      if (asJson) {
        cli.json({
          'version': doc['version'] ?? 0,
          if (project != null && project.isNotEmpty) 'project': project,
          'key': key,
          'value': value,
          'default': defaultValueForSetting(meta),
          'applies': meta.applies,
          'security': meta.security,
        });
      } else {
        cli.line(formatSettingValue(value));
      }
      return 0;
    }

    if (asJson) {
      cli.json({
        'version': doc['version'] ?? 0,
        if (doc.containsKey('updatedAt')) 'updatedAt': doc['updatedAt'],
        if (doc.containsKey('note')) 'note': doc['note'],
        if (doc.containsKey('editable')) 'editable': doc['editable'] == true,
        if (doc.containsKey('historyCount'))
          'historyCount': doc['historyCount'],
        if (project != null && project.isNotEmpty) 'project': project,
        'settings': normalized,
        if (project == null || project.isEmpty) 'projects': projects,
      });
      return 0;
    }

    final scope =
        project == null || project.isEmpty ? 'global' : 'project:$project';
    final updatedAt = '${doc['updatedAt'] ?? ''}';
    final note = '${doc['note'] ?? ''}';
    cli.line(
      'Version: v${doc['version'] ?? 0}  Scope: $scope'
      '${doc.containsKey('editable') ? '  Editable: ${doc['editable'] == true ? 'yes' : 'no'}' : ''}'
      '${doc.containsKey('historyCount') ? '  History: ${doc['historyCount']}' : ''}',
    );
    if (updatedAt.isNotEmpty) cli.line('Updated: $updatedAt');
    if (note.isNotEmpty) cli.line('Note: ${oneLine(note)}');

    final flat = flattenSettings(normalized, onlyNonDefault: !flag('all'));
    if (flat.isEmpty) {
      cli.note('All settings are at app defaults. Pass --all to list them.');
    } else {
      cli.line();
      printTable(
        cli,
        ['KEY', 'VALUE', 'APPLIES', 'RULE'],
        [
          for (final e in flat.entries)
            [
              e.key,
              formatSettingValue(e.value),
              lookupSettingMeta(e.key)?.applies ?? '-',
              lookupSettingMeta(e.key)?.security ?? '-',
            ],
        ],
      );
    }
    if ((project == null || project.isEmpty) && projects.isNotEmpty) {
      final names = projects.keys.map(oneLine).toList()..sort();
      cli.line('\nProject overrides: ${names.join(', ')}');
    }
    return 0;
  }
}

class SettingsSetCommand extends LogspyCommand {
  SettingsSetCommand(super.cli) {
    argParser
      ..addOption('file', abbr: 'f', help: 'JSON file of setting overrides.')
      ..addOption('project', help: 'Save overrides for this project only.')
      ..addOption('note', abbr: 'm', help: 'Revision note saved in history.');
    addJson();
  }

  @override
  String get name => 'set';

  @override
  String get description => 'Update server settings from key=value or --file.';

  @override
  List<Positional> get positionals => const [
    Positional(
      'key=value',
      'Setting assignment(s), unless --file is passed.',
      required: false,
      variadic: true,
    ),
  ];

  @override
  Future<int> execute() async {
    final filePath = option('file');
    if (values.isEmpty && (filePath == null || filePath.isEmpty)) {
      usageException('Pass at least one key=value or --file <path>.');
    }
    final project = option('project')?.trim();
    final note = option('note')?.trim();

    final overrides = <String, Object?>{};
    if (filePath != null && filePath.isNotEmpty) {
      overrides.addAll(
        loadSettingsOverridesFile(
          cli,
          filePath,
          project: project == null || project.isEmpty ? null : project,
        ),
      );
      // Validate file overrides before fetching the server document.
      applyOverridesMap(defaultSettingsMap(), overrides);
    }
    for (final raw in values) {
      final (k, v) = parseKeyValue(raw);
      overrides[k] = v;
    }

    final current = await cli.client.settings();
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
    if (project != null && project.isNotEmpty) {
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
      if (asJson) {
        cli.json({
          'version': version,
          'changed': false,
          'changes': const <Object>[],
        });
      } else {
        cli.note('No settings changed (still at v$version).');
      }
      return 0;
    }

    dropUnsupportedReports(current, nextGlobal, rawProjects);
    final saved = await cli.client.saveSettings(
      version: version,
      settings: nextGlobal,
      projects: rawProjects,
      note: note == null || note.isEmpty ? null : note,
    );
    final scope =
        project == null || project.isEmpty ? 'global' : 'project:$project';
    if (asJson) {
      cli.json({
        'version': saved['version'],
        'previousVersion': version,
        'scope': scope,
        'changed': true,
        'changes': [for (final c in changes) c.toJson()],
      });
      return 0;
    }
    cli.line('Saved $scope settings: v$version -> v${saved['version']}');
    printTable(
      cli,
      ['KEY', 'BEFORE', 'AFTER'],
      [
        for (final c in changes)
          [c.key, formatSettingValue(c.before), formatSettingValue(c.after)],
      ],
    );
    cli.note(
      'Connected devices get it now, others when they next connect or start.',
    );
    return 0;
  }
}

class SettingsResetCommand extends LogspyCommand {
  SettingsResetCommand(super.cli) {
    argParser
      ..addFlag(
        'all',
        negatable: false,
        help: 'Reset every setting in the chosen scope.',
      )
      ..addOption('project', help: 'Reset overrides for this project only.')
      ..addOption('note', abbr: 'm', help: 'Revision note saved in history.')
      ..addFlag(
        'yes',
        abbr: 'y',
        negatable: false,
        help: 'Do not ask before resetting all settings.',
      );
    addJson();
  }

  @override
  String get name => 'reset';

  @override
  String get description => 'Reset a setting, a group, or all settings.';

  @override
  List<Positional> get positionals => const [
    Positional('key|group', 'Setting key or group id.', required: false),
  ];

  @override
  Future<int> execute() async {
    final all = flag('all');
    if (all == values.isNotEmpty) {
      usageException('Pass a key/group or --all, not both or neither.');
    }
    final target = all ? null : values.first.trim();
    final project = option('project')?.trim();
    final note = option('note')?.trim();
    final scope =
        project == null || project.isEmpty ? 'global' : 'project:$project';

    // Validate the key or group upfront before asking or hitting the server.
    if (target != null) {
      resetSettingPath(defaultSettingsMap(), target);
    }
    if (all &&
        !flag('yes') &&
        !cli.confirm('Reset all $scope settings to defaults?')) {
      cli.note('Nothing changed.');
      return 1;
    }

    final current = await cli.client.settings();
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
    if (project != null && project.isNotEmpty) {
      final existing =
          rawProjects[project] is Map
              ? (rawProjects[project] as Map).cast<String, Object?>()
              : const <String, Object?>{};
      final updated = deepCopySettings(existing);
      resetSettingPath(updated, target);
      changes = diffSettings(existing, updated);
      if (all) {
        rawProjects.remove(project);
      } else {
        rawProjects[project] = updated;
      }
    } else {
      final updated = deepCopySettings(nextGlobal);
      resetSettingPath(updated, target);
      changes = diffSettings(nextGlobal, updated);
      nextGlobal = updated;
    }

    if (changes.isEmpty && !(all && project != null && project.isNotEmpty)) {
      if (asJson) {
        cli.json({
          'version': version,
          'changed': false,
          'changes': const <Object>[],
        });
      } else {
        cli.note('Already at defaults (still at v$version).');
      }
      return 0;
    }

    dropUnsupportedReports(current, nextGlobal, rawProjects);
    final saved = await cli.client.saveSettings(
      version: version,
      settings: nextGlobal,
      projects: rawProjects,
      note: note == null || note.isEmpty ? null : note,
    );
    if (asJson) {
      cli.json({
        'version': saved['version'],
        'previousVersion': version,
        'scope': scope,
        'changed': true,
        'changes': [for (final c in changes) c.toJson()],
      });
      return 0;
    }
    cli.line('Reset $scope settings: v$version -> v${saved['version']}');
    if (changes.isNotEmpty) {
      printTable(
        cli,
        ['KEY', 'BEFORE', 'AFTER'],
        [
          for (final c in changes)
            [c.key, formatSettingValue(c.before), formatSettingValue(c.after)],
        ],
      );
    }
    return 0;
  }
}

class SettingsSchemaCommand extends LogspyCommand {
  SettingsSchemaCommand(super.cli) {
    argParser
      ..addOption('group', help: 'Only settings in this group.')
      ..addOption('key', help: 'Show full details for one setting key.');
    addJson();
  }

  @override
  String get name => 'schema';

  @override
  String get description => 'List the settings schema (offline).';

  @override
  Future<int> execute() async {
    final groupId = option('group')?.trim();
    final key = option('key')?.trim();

    if (key != null && key.isNotEmpty) {
      final meta = lookupSettingMeta(key);
      if (meta == null) {
        throw LogspyException(
          'Unknown setting "$key". Run `logspy settings schema` to list valid '
          'keys.',
        );
      }
      if (asJson) {
        cli.json({
          'key': meta.key,
          'group': meta.group,
          'label': meta.label,
          'type': meta.type,
          'applies': meta.applies,
          'security': meta.security,
          'description': meta.description,
          'options': meta.options,
          'min': meta.min,
          'max': meta.max,
          'maxItems': meta.maxItems,
          'maxLength': meta.maxLength,
          'cliExample': meta.cliExample,
          'docsUrl': meta.docsUrl,
        });
        return 0;
      }
      cli
        ..line('${meta.key} — ${meta.label}', '1')
        ..line('Group: ${meta.group}  Type: ${meta.type}')
        ..line('Applies: ${meta.applies}  Rule: ${meta.security}');
      final c = _constraintsOf(meta);
      if (c.isNotEmpty) cli.line('Constraints: $c');
      cli
        ..line()
        ..line(meta.description)
        ..line()
        ..line('Example: ${meta.cliExample}')
        ..line('Docs: ${meta.docsUrl}');
      return 0;
    }

    if (groupId != null &&
        groupId.isNotEmpty &&
        lookupSettingGroup(groupId) == null) {
      final ids = logspySettingGroups.map((g) => g.id).join(', ');
      throw LogspyException('Unknown group "$groupId". Choose one of: $ids.');
    }

    final groups =
        groupId == null || groupId.isEmpty
            ? logspySettingGroups
            : [lookupSettingGroup(groupId)!];
    final items = [
      for (final m in logspySettingsCatalog)
        if (groupId == null || groupId.isEmpty || m.group == groupId) m,
    ];

    if (asJson) {
      cli.json({
        'schemaVersion': logspySettingsSchemaVersion,
        'docsBaseUrl': logspySettingsDocsBaseUrl,
        'groups': [
          for (final g in groups)
            {'id': g.id, 'title': g.title, 'summary': g.summary},
        ],
        'settings': [
          for (final m in items)
            {
              'key': m.key,
              'group': m.group,
              'label': m.label,
              'type': m.type,
              'applies': m.applies,
              'security': m.security,
              'description': m.description,
              'options': m.options,
              'min': m.min,
              'max': m.max,
              'maxItems': m.maxItems,
              'maxLength': m.maxLength,
              'cliExample': m.cliExample,
              'docsUrl': m.docsUrl,
            },
        ],
      });
      return 0;
    }

    for (final g in groups) {
      cli.line('${g.title} (${g.id})', '1');
      final gItems = items.where((m) => m.group == g.id).toList();
      printTable(
        cli,
        ['KEY', 'TYPE', 'APPLIES', 'RULE', 'LABEL'],
        [
          for (final m in gItems)
            [m.key, m.type, m.applies, m.security, m.label],
        ],
      );
      cli.line();
    }
    return 0;
  }
}

class SettingsHistoryCommand extends LogspyCommand {
  SettingsHistoryCommand(super.cli) {
    addJson();
  }

  @override
  String get name => 'history';

  @override
  String get description => 'List previous settings revisions.';

  @override
  Future<int> execute() async {
    final revisions = await cli.client.settingsHistory();
    if (asJson) {
      cli.json(revisions);
      return 0;
    }
    if (revisions.isEmpty) {
      cli.note('No previous settings revisions.');
      return 0;
    }
    printTable(
      cli,
      ['VERSION', 'UPDATED', 'NOTE', 'PROJECTS'],
      [
        for (final r in revisions)
          [
            'v${r['version'] ?? '-'}',
            '${r['updatedAt'] ?? '-'}',
            '${r['note'] ?? ''}',
            r['projects'] is Map ? (r['projects'] as Map).keys.join(', ') : '',
          ],
      ],
    );
    return 0;
  }
}

class SettingsRollbackCommand extends LogspyCommand {
  SettingsRollbackCommand(super.cli) {
    argParser
      ..addOption('note', abbr: 'm', help: 'Revision note saved in history.')
      ..addFlag(
        'yes',
        abbr: 'y',
        negatable: false,
        help: 'Do not ask before rolling back.',
      );
    addJson();
  }

  @override
  String get name => 'rollback';

  @override
  String get description => 'Roll settings back to a saved revision.';

  @override
  List<Positional> get positionals => const [
    Positional('version', 'Target revision number from `settings history`.'),
  ];

  @override
  Future<int> execute() async {
    final target = int.tryParse(values.first.replaceFirst(RegExp(r'^v'), ''));
    if (target == null || target < 0) {
      usageException('Version must be a non-negative integer.');
    }
    final currentDoc = await cli.client.settings();
    final currentVersion =
        currentDoc['version'] is int ? currentDoc['version'] as int : 0;
    if (!flag('yes') &&
        !cli.confirm('Roll back settings from v$currentVersion to v$target?')) {
      cli.note('Nothing changed.');
      return 1;
    }
    final saved = await cli.client.rollbackSettings(
      version: currentVersion,
      targetVersion: target,
      note: option('note')?.trim(),
    );
    if (asJson) {
      cli.json(saved);
      return 0;
    }
    cli.line('Rolled back to v$target (saved as v${saved['version']}).');
    cli.note(
      'Connected devices get it now, others when they next connect or start.',
    );
    return 0;
  }
}

class SettingsPushCommand extends LogspyCommand {
  SettingsPushCommand(super.cli) {
    argParser
      ..addFlag(
        'all',
        negatable: false,
        help: 'Reload every connected device that can be controlled.',
      )
      ..addFlag(
        'yes',
        abbr: 'y',
        negatable: false,
        help: 'Do not ask before pushing to more than one device.',
      );
    addJson();
  }

  @override
  String get name => 'push';

  @override
  String get description =>
      'Ask a device that is behind to read the settings again.';

  @override
  List<Positional> get positionals => const [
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
    final all = flag('all');
    if (all == values.isNotEmpty) {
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
        cli.note('No device to reload.');
        if (asJson) cli.json(const <Object>[]);
        return 0;
      }
    } else {
      for (final n in values) {
        final d = await cli.client.device(n);
        targets[d.address] = d;
      }
    }
    if (targets.length > 1 &&
        !flag('yes') &&
        !cli.confirm('Reload settings on ${targets.length} devices?')) {
      cli.note('Nothing changed.');
      return 1;
    }

    final results = <Map<String, Object?>>[];
    var code = 0;
    for (final d in targets.values) {
      var c = 0;
      String reply;
      try {
        final r = await cli.client.pushSettings(d.address);
        reply = r.text;
        if (!r.ok) c = 1;
      } on LogspyTimeoutException catch (e) {
        reply = e.message;
        c = 3;
      } on LogspyException catch (e) {
        reply = e.message;
        c = 1;
      }
      final row = {
        'address': d.address,
        'title': d.title,
        'ok': c == 0,
        'reply': redact(reply),
      };
      results.add(row);
      if (c != 0 && code != 1) code = c;
      if (!asJson) {
        final text =
            '${oneLine(d.title)} (${oneLine(d.address)}): ${row['reply']}';
        if (c == 0) {
          cli.line(text);
        } else {
          cli.note(text);
        }
      }
    }
    if (asJson) cli.json(results);
    return code;
  }
}

class SettingsTryCommand extends LogspyCommand {
  SettingsTryCommand(super.cli) {
    argParser.addFlag(
      'stop',
      negatable: false,
      help: 'End the trial: back to the published settings.',
    );
    addJson();
  }

  @override
  String get name => 'try';

  @override
  String get description =>
      'Try draft settings on one device without publishing them.';

  @override
  List<Positional> get positionals => const [
    Positional('device', 'Device.'),
    Positional(
      'file|key=value',
      'A JSON file of settings, or assignments, unless --stop.',
      required: false,
      variadic: true,
    ),
  ];

  @override
  List<int> get exitCodes => const [0, 1, 2, 3, 64];

  @override
  Future<int> execute() async {
    final stop = flag('stop');
    final args = values.skip(1).toList();
    if (stop == args.isNotEmpty) {
      usageException('Pass a file or key=value settings, or --stop.');
    }
    final overrides = <String, Object?>{};
    for (final raw in args) {
      if (raw.contains('=')) {
        final (k, v) = parseKeyValue(raw);
        overrides[k] = v;
      } else {
        overrides.addAll(loadSettingsOverridesFile(cli, raw));
      }
    }
    final draft = stop ? null : draftSettings(overrides);
    if (draft != null && draft.isEmpty) {
      usageException('The draft sets nothing.');
    }
    // Too large a draft fails before a device is looked up.
    trySettingsCommand(draft);
    final device = await cli.client.device(values.first);
    final reply = await cli.client.trySettings(device.address, draft);
    if (asJson) {
      cli.json({
        'address': device.address,
        'title': device.title,
        'ok': reply.ok,
        'reply': redact(reply.text),
      });
    } else if (reply.ok) {
      cli.line(redact(reply.text));
    } else {
      cli.note(reply.text);
    }
    return reply.ok ? 0 : 1;
  }
}
