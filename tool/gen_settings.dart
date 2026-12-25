// Generates remote settings schema artifacts from tool/settings_schema.json:
//
//   - server/src/generated/settings-schema.json
//   - server/backend/settings-schema.json (the same)
//   - packages/logspy/lib/src/core/remote_settings_schema.g.dart
//   - packages/logspy_mcp/lib/src/settings_schema.g.dart
//   - docs/settings-reference.md
//
// and the Lab engine, which runs the device's own rules:
//
//   - packages/logspy_mcp/lib/src/rules/   (copies of logspy's rules)
//   - server/src/generated/lab-engine.js   (the engine compiled for the web Lab;
//     --check compares the hash of its Dart sources, not the bytes)
//
// Usage:
//   dart run tool/gen_settings.dart           write all generated files
//   dart run tool/gen_settings.dart --check   exit 1 if any file is stale
//
// Pure Dart, dart:io + dart:convert only.
import 'dart:convert';
import 'dart:io';

void main(List<String> args) {
  final check = args.contains('--check');
  if (args.any((a) => a != '--check')) {
    stderr.writeln('Usage: dart run tool/gen_settings.dart [--check]');
    exit(64);
  }
  final root = File(Platform.script.toFilePath()).parent.parent.path;
  final raw = File('$root/tool/settings_schema.json').readAsStringSync();
  final doc = (jsonDecode(raw) as Map).cast<String, Object?>();
  final groups = (doc['groups']! as List)
      .cast<Map<Object?, Object?>>()
      .map((m) => m.cast<String, Object?>())
      .toList();
  final settings = (doc['settings']! as List)
      .cast<Map<Object?, Object?>>()
      .map((m) => m.cast<String, Object?>())
      .toList();

  final enrichedSettings = [
    for (final s in settings)
      {
        ...s,
        'docsAnchor': _anchor(s['key']! as String),
      },
  ];
  final stringDefaults = _stringDefaults(
    File('$root/packages/logspy/lib/src/ui/strings.dart').readAsStringSync(),
  );
  final enrichedDoc = <String, Object?>{
    'schemaVersion': doc['schemaVersion'],
    'docsBaseUrl': doc['docsBaseUrl'],
    'groups': groups,
    'settings': enrichedSettings,
    'stringDefaults': stringDefaults,
  };

  final prettyJson = '${const JsonEncoder.withIndent('  ').convert(enrichedDoc)}\n';
  final outputs = <String, String>{
    'server/src/generated/settings-schema.json': prettyJson,
    // Embedded by the Go server. backend/*.json is ignored: `git add -f`.
    'server/backend/settings-schema.json': prettyJson,
    'packages/logspy/lib/src/core/remote_settings_schema.g.dart': _formatDart(
      _dartSchema(enrichedDoc, lineWidth: 100),
      lineWidth: 100,
      languageVersion: '3.6',
    ),
    'packages/logspy_mcp/lib/src/settings_schema.g.dart': _formatDart(
      _dartSchema(enrichedDoc, lineWidth: 80),
      lineWidth: 80,
      languageVersion: '3.7',
    ),
    'docs/settings-reference.md': _markdown(enrichedDoc),
    ..._deviceCopies(root),
  };
  final engineHash = _engineHash(root, outputs);

  if (check) {
    final stale = <String>[];
    for (final entry in outputs.entries) {
      final file = File('$root/${entry.key}');
      if (!file.existsSync() || file.readAsStringSync() != entry.value) {
        stale.add(entry.key);
      }
    }
    for (final path in _unknownCopies(root, outputs)) {
      stale.add('$path (delete it)');
    }
    if (!_engineUpToDate(root, engineHash)) stale.add(_enginePath);
    if (stale.isEmpty) {
      stdout.writeln('Generated settings files are up to date.');
      return;
    }
    stderr.writeln(
      'Stale settings files: ${stale.join(', ')}. '
      'Run: dart run tool/gen_settings.dart',
    );
    exit(1);
  }

  for (final entry in outputs.entries) {
    final file = File('$root/${entry.key}');
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(entry.value);
  }
  for (final path in _unknownCopies(root, outputs)) {
    File('$root/$path').deleteSync();
  }
  _compileEngine(root, engineHash);
  stdout.writeln('Wrote ${outputs.keys.join(', ')}, $_enginePath.');
}

const _deviceLib = 'packages/logspy/lib/src';
const _labLib = 'packages/logspy_mcp/lib/src';
const _engineEntry = 'packages/logspy_mcp/tool/lab_engine_web.dart';
const _enginePath = 'server/src/generated/lab-engine.js';
const _engineMark = '// logspy-lab-engine sources ';

String _read(String path) => File(path).readAsStringSync().replaceAll('\r\n', '\n');

String _copy(String from, String body) => _formatDart(
      '// GENERATED CODE. DO NOT EDIT BY HAND.\n'
      '// Copied by tool/gen_settings.dart from $_deviceLib/$from.\n'
      '// Formatted here at 80 columns.\n'
      '// ignore_for_file: curly_braces_in_flow_control_structures\n\n'
      '$body',
      lineWidth: 80,
      languageVersion: '3.7',
    );

// The device's pure Dart rules, each file whole.
Map<String, String> _deviceCopies(String root) {
  final rules = [
    for (final f in Directory('$root/$_deviceLib/rules').listSync())
      if (f is File && f.path.endsWith('.dart')) f.uri.pathSegments.last,
  ]..sort();
  return {
    for (final name in rules)
      '$_labLib/rules/$name': _copy('rules/$name', _read('$root/$_deviceLib/rules/$name')),
  };
}

// Files in the copied folders that no longer have a source.
List<String> _unknownCopies(String root, Map<String, String> outputs) => [
      for (final folder in ['$_labLib/rules', '$_labLib/device'])
        if (Directory('$root/$folder').existsSync())
          for (final f in Directory('$root/$folder').listSync())
            if (f is File && !outputs.containsKey('$folder/${f.uri.pathSegments.last}'))
              '$folder/${f.uri.pathSegments.last}',
    ];

// FNV-1a over everything the compiled engine is made of. The generated copies
// are taken from [outputs], so --check sees a changed device file too.
String _engineHash(String root, Map<String, String> outputs) {
  final sources = <String, String>{
    for (final e in outputs.entries)
      if (e.key.startsWith('$_labLib/rules/')) e.key: e.value,
    for (final f in Directory('$root/$_labLib').listSync())
      if (f is File && f.uri.pathSegments.last.startsWith('lab'))
        '$_labLib/${f.uri.pathSegments.last}': _read(f.path),
    _engineEntry: _read('$root/$_engineEntry'),
  };
  var hash = 0xcbf29ce484222325;
  for (final key in sources.keys.toList()..sort()) {
    for (final byte in utf8.encode('$key\n${sources[key]}\n')) {
      hash = (hash ^ byte) * 0x100000001b3;
    }
  }
  String half(int v) => v.toRadixString(16).padLeft(8, '0');
  return 'fnv1a64:${half(hash >>> 32)}${half(hash & 0xffffffff)}';
}

bool _engineUpToDate(String root, String hash) {
  final file = File('$root/$_enginePath');
  return file.existsSync() && _read(file.path).startsWith('$_engineMark$hash\n');
}

// An ES module, so that Vite and node can import it. dart2js looks for `self`.
void _compileEngine(String root, String hash) {
  final dir = Directory.systemTemp.createTempSync('logspy_lab_engine_');
  try {
    final result = Process.runSync(
      Platform.resolvedExecutable,
      ['compile', 'js', '-O2', '--no-source-maps', '-o', '${dir.path}/engine.js', _engineEntry],
      workingDirectory: root,
    );
    if (result.exitCode != 0) {
      stderr.writeln('dart compile js failed:\n${result.stdout}\n${result.stderr}');
      exit(result.exitCode);
    }
    final js = File('${dir.path}/engine.js').readAsStringSync();
    File('$root/$_enginePath').writeAsStringSync(
      '$_engineMark$hash\n'
      '// GENERATED CODE. DO NOT EDIT BY HAND. Run: dart run tool/gen_settings.dart\n'
      '/* eslint-disable */\n'
      'const self = globalThis;\n'
      '$js\n'
      'export default globalThis.logspyLabEngine;\n',
    );
  } finally {
    dir.deleteSync(recursive: true);
  }
}

// The `this.name = 'English'` defaults of the LogSpyStrings constructor.
Map<String, String> _stringDefaults(String source) {
  final start = source.indexOf('const LogSpyStrings({');
  final end = source.indexOf('\n  });', start);
  if (start < 0 || end < 0) {
    stderr.writeln('The LogSpyStrings constructor was not found in strings.dart.');
    exit(70);
  }
  const literal = r"""(?:'(?:\\.|[^'\\])*'|"(?:\\.|[^"\\])*")""";
  final field = RegExp('this\\.(\\w+)\\s*=\\s*($literal(?:\\s*$literal)*)');
  String unquote(String part) => part.substring(1, part.length - 1).replaceAllMapped(
        RegExp(r'\\(.)'),
        (m) => m[1] == 'n' ? '\n' : m[1]!,
      );
  final defaults = {
    for (final m in field.allMatches(source.substring(start, end)))
      m[1]!: RegExp(literal).allMatches(m[2]!).map((p) => unquote(p[0]!)).join(),
  };
  final fields = RegExp(r'^  final String (\w+);', multiLine: true).allMatches(source);
  final missing = [
    for (final m in fields)
      if (!defaults.containsKey(m[1])) m[1],
  ];
  if (missing.isNotEmpty) {
    stderr.writeln('No default found for: ${missing.join(', ')}.');
    exit(70);
  }
  return defaults;
}

String _anchor(String key) => 'setting-${key.toLowerCase().replaceAll('.', '-')}';

String _formatDart(
  String source, {
  required int lineWidth,
  String? languageVersion,
}) {
  final dir = Directory.systemTemp.createTempSync('logspy_gen_settings_');
  try {
    final file = File('${dir.path}/out.dart')..writeAsStringSync(source);
    final result = Process.runSync(
      Platform.resolvedExecutable,
      [
        'format',
        '-l',
        '$lineWidth',
        // A file outside a package would get the newest style.
        if (languageVersion != null) '--language-version=$languageVersion',
        file.path,
      ],
    );
    if (result.exitCode != 0) {
      stderr.writeln('dart format failed: ${result.stderr}');
      exit(result.exitCode);
    }
    return file.readAsStringSync();
  } finally {
    dir.deleteSync(recursive: true);
  }
}

String _dartString(String value) {
  final escaped = value
      .replaceAll(r'\', r'\\')
      .replaceAll("'", r"\'")
      .replaceAll(r'$', r'\$')
      .replaceAll('\n', r'\n');
  return "'$escaped'";
}

String _dartSchema(Map<String, Object?> doc, {required int lineWidth}) {
  final groups = (doc['groups']! as List).cast<Map<String, Object?>>();
  final settings = (doc['settings']! as List).cast<Map<String, Object?>>();
  final out = StringBuffer()
    ..writeln('// GENERATED CODE — DO NOT EDIT BY HAND.')
    ..writeln('// Written by tool/gen_settings.dart from tool/settings_schema.json.')
    ..writeln('// ignore_for_file: lines_longer_than_80_chars')
    ..writeln()
    ..writeln('/// Version of the remote settings schema.')
    ..writeln('const int logspySettingsSchemaVersion = ${doc['schemaVersion']};')
    ..writeln()
    ..writeln('/// Base URL of the settings reference on the docs website.')
    ..writeln(
      'const String logspySettingsDocsBaseUrl = ${_dartString(doc['docsBaseUrl']! as String)};',
    )
    ..writeln()
    ..writeln('/// Metadata for one group of remote settings.')
    ..writeln('class LogSpySettingGroupMeta {')
    ..writeln('  /// Creates group metadata.')
    ..writeln('  const LogSpySettingGroupMeta({')
    ..writeln('    required this.id,')
    ..writeln('    required this.title,')
    ..writeln('    required this.summary,')
    ..writeln('  });')
    ..writeln()
    ..writeln('  /// Stable group identifier.')
    ..writeln('  final String id;')
    ..writeln()
    ..writeln('  /// Human-readable group title.')
    ..writeln('  final String title;')
    ..writeln()
    ..writeln('  /// Short explanation of the group.')
    ..writeln('  final String summary;')
    ..writeln('}')
    ..writeln()
    ..writeln('/// Metadata for one remote setting.')
    ..writeln('class LogSpySettingMeta {')
    ..writeln('  /// Creates setting metadata.')
    ..writeln('  const LogSpySettingMeta({')
    ..writeln('    required this.key,')
    ..writeln('    required this.group,')
    ..writeln('    required this.label,')
    ..writeln('    required this.type,')
    ..writeln('    required this.applies,')
    ..writeln('    required this.security,')
    ..writeln('    required this.description,')
    ..writeln('    required this.docsAnchor,')
    ..writeln('    required this.cliExample,')
    ..writeln('    this.options = const [],')
    ..writeln('    this.min,')
    ..writeln('    this.max,')
    ..writeln('    this.maxItems,')
    ..writeln('    this.maxLength,')
    ..writeln('  });')
    ..writeln()
    ..writeln('  /// Dotted setting path (for example `privacy.maxBodyBytes`).')
    ..writeln('  final String key;')
    ..writeln()
    ..writeln('  /// Owning group id.')
    ..writeln('  final String group;')
    ..writeln()
    ..writeln('  /// Short display label.')
    ..writeln('  final String label;')
    ..writeln()
    ..writeln('  /// Schema value type.')
    ..writeln('  final String type;')
    ..writeln()
    ..writeln("  /// When changes take effect: `'live'` or `'next_start'`.")
    ..writeln('  final String applies;')
    ..writeln()
    ..writeln("  /// Who wins between app and panel: `'app_limit_wins'` or `'panel_decides'`.")
    ..writeln('  final String security;')
    ..writeln()
    ..writeln('  /// Plain-language description shown in GUI, CLI and docs.')
    ..writeln('  final String description;')
    ..writeln()
    ..writeln('  /// Heading anchor on `docs/settings-reference.md`.')
    ..writeln('  final String docsAnchor;')
    ..writeln()
    ..writeln('  /// Example CLI invocation.')
    ..writeln('  final String cliExample;')
    ..writeln()
    ..writeln('  /// Allowed enum values, when applicable.')
    ..writeln('  final List<String> options;')
    ..writeln()
    ..writeln('  /// Minimum numeric value, when applicable.')
    ..writeln('  final num? min;')
    ..writeln()
    ..writeln('  /// Maximum numeric value, when applicable.')
    ..writeln('  final num? max;')
    ..writeln()
    ..writeln('  /// Maximum list or map entries, when applicable.')
    ..writeln('  final int? maxItems;')
    ..writeln()
    ..writeln('  /// Maximum string length, when applicable.')
    ..writeln('  final int? maxLength;')
    ..writeln()
    ..writeln('  /// Full URL to this setting on the docs website.')
    ..writeln("  String get docsUrl => '\$logspySettingsDocsBaseUrl/\$docsAnchor';")
    ..writeln('}')
    ..writeln()
    ..writeln('/// Ordered remote setting groups.')
    ..writeln('const List<LogSpySettingGroupMeta> logspySettingGroups = [');
  for (final g in groups) {
    out
      ..writeln('  LogSpySettingGroupMeta(')
      ..writeln('    id: ${_dartString(g['id']! as String)},')
      ..writeln('    title: ${_dartString(g['title']! as String)},')
      ..writeln('    summary: ${_dartString(g['summary']! as String)},')
      ..writeln('  ),');
  }
  out
    ..writeln('];')
    ..writeln()
    ..writeln('/// Every text of the on-device UI by its `LogSpyStrings` name, in English.')
    ..writeln('const Map<String, String> logspyStringDefaults = {');
  for (final e in (doc['stringDefaults']! as Map<String, String>).entries) {
    out.writeln('  ${_dartString(e.key)}: ${_dartString(e.value)},');
  }
  out
    ..writeln('};')
    ..writeln()
    ..writeln('/// All remote settings defined by the canonical schema.')
    ..writeln('const List<LogSpySettingMeta> logspySettingsCatalog = [');
  for (final s in settings) {
    final options = (s['options'] as List?)?.cast<String>() ?? const <String>[];
    out
      ..writeln('  LogSpySettingMeta(')
      ..writeln('    key: ${_dartString(s['key']! as String)},')
      ..writeln('    group: ${_dartString(s['group']! as String)},')
      ..writeln('    label: ${_dartString(s['label']! as String)},')
      ..writeln('    type: ${_dartString(s['type']! as String)},')
      ..writeln('    applies: ${_dartString(s['applies']! as String)},')
      ..writeln('    security: ${_dartString(s['security']! as String)},')
      ..writeln('    description: ${_dartString(s['description']! as String)},')
      ..writeln('    docsAnchor: ${_dartString(s['docsAnchor']! as String)},')
      ..writeln('    cliExample: ${_dartString(s['cliExample']! as String)},');
    if (options.isNotEmpty) {
      out.writeln('    options: [${options.map(_dartString).join(', ')}],');
    }
    if (s['min'] != null) out.writeln('    min: ${s['min']},');
    if (s['max'] != null) out.writeln('    max: ${s['max']},');
    if (s['maxItems'] != null) out.writeln('    maxItems: ${s['maxItems']},');
    if (s['maxLength'] != null) out.writeln('    maxLength: ${s['maxLength']},');
    out.writeln('  ),');
  }
  out.writeln('];');
  return out.toString();
}

String _markdown(Map<String, Object?> doc) {
  final groups = (doc['groups']! as List).cast<Map<String, Object?>>();
  final settings = (doc['settings']! as List).cast<Map<String, Object?>>();
  final out = StringBuffer()
    ..writeln('# Settings reference')
    ..writeln()
    ..writeln(
      'Every setting you can configure from the [Admin Panel](admin-panel.md), '
      'test in [LOGSPY Lab](lab.md), or manage with `logspy settings`. '
      'An app needs only `LOGSPY_ENABLED=true` and `LOGSPY_SERVER=host:port`; '
      'what its own code does not limit can then be set on the server. The '
      '[Admin Panel](admin-panel.md) page says when a change arrives, how project '
      'overrides join the global values and what the panel cannot set.',
    )
    ..writeln()
    ..writeln(
      '> Generated from `tool/settings_schema.json` by `dart run tool/gen_settings.dart`. '
      'Do not edit by hand.',
    )
    ..writeln()
    ..writeln('## Security and merge rules')
    ..writeln()
    ..writeln(
      '**What the app\'s own code limits, the panel cannot open. Everything else the panel '
      'decides.**',
    )
    ..writeln()
    ..writeln(
      '- **App limit wins:** a `capture.*` switch is on only when the app and the server '
      'have it on; redaction names and patterns and `capture.ignoreUrls` are joined with '
      'the app\'s own; byte limits are the lowest. Once the server has a body limit, every '
      'matching URL entry counts. `tracking.remoteControl` can turn remote control off, but '
      'never back on for an app that set `remoteControl: false`. `tracking.mode` cannot '
      'make an on-demand app capture from the start, and a tester\'s saved choice on the '
      'device wins over both. `reports.errors` and `reports.requests` are off until set to '
      '`true`, and stay off for an app that set `allowReports: false`.',
    )
    ..writeln(
      '- **Panel decides:** the look, the texts, the button, `ui.showButton`, the titles, the '
      'time zone and `tracking.keepLastRun` override the app when set. Leaving a field unset '
      '(`null`) goes back to the app.',
    )
    ..writeln(
      '- **Not in the panel:** `enabled`, `server`, `ssl`, `secret` and `project`, which are '
      'needed to find the settings, and code such as widgets and functions.',
    )
    ..writeln(
      '- **Password required to write:** Saving or rolling back settings requires `AUTH_PASSWORD` '
      'on the server. Devices read settings without a password, so never put secrets in them.',
    )
    ..writeln();

  for (final g in groups) {
    final gid = g['id']! as String;
    final items = settings.where((s) => s['group'] == gid).toList();
    out
      ..writeln('## ${g['title']}')
      ..writeln()
      ..writeln(g['summary'])
      ..writeln()
      ..writeln('| Setting | Type | Applies | Rule | Summary |')
      ..writeln('| --- | --- | --- | --- | --- |');
    for (final s in items) {
      final key = s['key']! as String;
      final anchor = s['docsAnchor']! as String;
      final applies = s['applies'] == 'live' ? 'Live' : 'Next start';
      final security = switch (s['security']) {
        'app_limit_wins' => 'app limit wins',
        _ => 'panel decides',
      };
      out.writeln(
        '| [`$key`](#$anchor) | `${s['type']}` | $applies | $security | ${s['label']} |',
      );
    }
    out.writeln();
    for (final s in items) {
      final key = s['key']! as String;
      final anchor = s['docsAnchor']! as String;
      final applies = s['applies'] == 'live' ? 'Live' : 'Next start';
      final security = switch (s['security']) {
        'app_limit_wins' => 'app limit wins',
        _ => 'panel decides',
      };
      final options = (s['options'] as List?)?.cast<String>() ?? const <String>[];
      final constraints = <String>[
        if (options.isNotEmpty) 'Allowed: ${options.map((o) => '`$o`').join(', ')}',
        if (s['min'] != null || s['max'] != null)
          'Range: `${s['min'] ?? '-'} .. ${s['max'] ?? '-'}`',
        if (s['maxItems'] != null) 'Max entries: `${s['maxItems']}`',
        if (s['maxLength'] != null) 'Max length: `${s['maxLength']}` chars',
      ];
      out
        ..writeln('<a id="$anchor"></a>')
        ..writeln('### `$key`')
        ..writeln()
        ..writeln('${s['description']}')
        ..writeln()
        ..writeln(
          '- **Label:** ${s['label']} · **Type:** `${s['type']}` · '
          '**Applies:** $applies · **Rule:** $security',
        );
      if (constraints.isNotEmpty) {
        out.writeln('- **Constraints:** ${constraints.join(' · ')}');
      }
      out
        ..writeln('- **CLI:** `${s['cliExample']}`')
        ..writeln();
    }
  }
  return out.toString();
}
