// Writes llms.txt and llms-full.txt from README.md and docs/.
//
//   dart run tool/gen_llms.dart           write both files
//   dart run tool/gen_llms.dart --check   exit 1 if the files on disk differ
//
// llms.txt follows https://llmstxt.org: an index with one link per docs page.
// llms-full.txt is the README and every docs page in one file, each part
// preceded by a `# <path>` heading. Titles come from each page's first `# `
// heading and summaries from its first paragraph. Pure Dart, dart:io only.
import 'dart:io';

const _rawBase = 'https://raw.githubusercontent.com/alisinaee/logspy/main';
const _pubBase = 'https://pub.dev/packages';

const _summary = 'Remote debugging for Flutter: console, errors, network calls '
    'and navigation from any device, live in your browser.';

const _packages = <(String, String)>[
  ('logspy_core', 'Pure-Dart core client and secret scrubber, with no Flutter dependency.'),
  ('logspy', 'The SDK. Console, errors, network, navigation, viewer, recordings.'),
  ('logspy_dio', 'A read-only Dio interceptor.'),
  ('logspy_talker', 'Sends Talker logs to LOGSPY and keeps your Talker setup.'),
  ('logspy_logger', 'Adapter for package:logger.'),
  ('logspy_logging', 'Adapter for package:logging.'),
  ('logspy_bloc', 'Read-only BlocObserver for Bloc.'),
  ('logspy_riverpod', 'Read-only ProviderObserver for Riverpod.'),
  ('logspy_graphql', 'Read-only GraphQL Link.'),
  ('logspy_grpc', 'Read-only gRPC ClientInterceptor.'),
  ('logspy_chopper', 'Read-only Chopper interceptor.'),
  ('logspy_hive', 'Read-only storage provider for Hive boxes.'),
  ('logspy_drift', 'Read-only Drift query interceptor.'),
  ('logspy_mcp', 'An MCP server so AI agents can read, and if allowed control, a device.'),
  ('logspy_cli', 'The logspy command: read and control devices from a terminal.'),
];

const _optional = <(String, String)>[
  ('README.md', 'The main README: features, quick start and platform table.'),
  ('MIGRATION.md', 'Breaking changes between LOGSPY versions.'),
  ('CONTRIBUTING.md', 'How the repo works and what a pull request needs.'),
  ('skills/logspy-setup/SKILL.md', 'Agent Skill that adds LOGSPY to a Flutter app.'),
  (
    'skills/logspy-debug/SKILL.md',
    "Agent Skill that reads a running app's logs through logspy_mcp."
  ),
  ('skills/logspy-cli/SKILL.md', 'Agent Skill that debugs an app with the logspy command.'),
  ('llms-full.txt', 'The README and every docs page in one file.'),
];

void main(List<String> args) {
  final check = args.contains('--check');
  if (args.any((a) => a != '--check')) {
    stderr.writeln('Usage: dart run tool/gen_llms.dart [--check]');
    exit(64);
  }
  final root = File(Platform.script.toFilePath()).parent.parent.path;
  final outputs = <String, String>{
    'llms.txt': _index(root),
    'llms-full.txt': _full(root),
  };

  if (check) {
    final stale = <String>[];
    for (final entry in outputs.entries) {
      final file = File('$root/${entry.key}');
      if (!file.existsSync() || file.readAsStringSync() != entry.value) {
        stale.add(entry.key);
      }
    }
    if (stale.isEmpty) {
      stdout.writeln('llms.txt and llms-full.txt are up to date.');
      return;
    }
    stderr.writeln(
      '${stale.join(' and ')} differ from the docs. '
      'Run: dart run tool/gen_llms.dart',
    );
    exit(1);
  }

  for (final entry in outputs.entries) {
    File('$root/${entry.key}').writeAsStringSync(entry.value);
  }
  stdout.writeln('Wrote ${outputs.keys.join(' and ')}.');
}

String _read(String root, String path) =>
    File('$root/$path').readAsStringSync().replaceAll('\r\n', '\n');

/// Docs pages as paths relative to the repo root: `docs/README.md` first,
/// then the pages in the order `docs/README.md` links them, then the rest.
List<String> _docPages(String root) {
  final all = <String>[
    for (final entity in Directory('$root/docs').listSync(recursive: true))
      if (entity is File && entity.path.endsWith('.md'))
        entity.path.substring(root.length + 1).replaceAll(r'\', '/'),
  ]..sort();

  final ordered = <String>['docs/README.md'];
  final linked = RegExp(r'\]\(([^)#]+\.md)(?:#[^)]*)?\)');
  for (final match in linked.allMatches(_read(root, 'docs/README.md'))) {
    final path = 'docs/${match.group(1)}';
    if (all.contains(path) && !ordered.contains(path)) ordered.add(path);
  }
  for (final path in all) {
    if (!ordered.contains(path)) ordered.add(path);
  }
  return ordered;
}

String _title(String text, String path) {
  for (final line in text.split('\n')) {
    if (line.startsWith('# ')) return line.substring(2).trim();
  }
  return path;
}

/// The first paragraph after the title, on one line, links reduced to text.
String _firstParagraph(String text) {
  final lines = text.split('\n');
  var i = 0;
  while (i < lines.length && !lines[i].startsWith('# ')) {
    i++;
  }
  i++;
  while (i < lines.length && lines[i].trim().isEmpty) {
    i++;
  }
  final buffer = <String>[];
  while (i < lines.length && lines[i].trim().isNotEmpty) {
    final line = lines[i].trim();
    if (line.startsWith('#') || line.startsWith('```') || line.startsWith('|')) {
      break;
    }
    buffer.add(line.startsWith('> ') ? line.substring(2) : line);
    i++;
  }
  return buffer
      .join(' ')
      .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]*\)'), (m) => m.group(1)!)
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

String _index(String root) {
  final out = StringBuffer()
    ..writeln('# LOGSPY')
    ..writeln()
    ..writeln('> $_summary')
    ..writeln()
    ..writeln('## Docs')
    ..writeln();
  for (final path in _docPages(root)) {
    final text = _read(root, path);
    final summary = _firstParagraph(text);
    out.writeln(
      '- [${_title(text, path)}]($_rawBase/$path)'
      '${summary.isEmpty ? '' : ': $summary'}',
    );
  }
  out
    ..writeln()
    ..writeln('## Packages')
    ..writeln();
  for (final (name, about) in _packages) {
    out.writeln('- [$name]($_pubBase/$name): $about');
  }
  out
    ..writeln()
    ..writeln('## Optional')
    ..writeln();
  for (final (path, about) in _optional) {
    out.writeln('- [$path]($_rawBase/$path): $about');
  }
  return out.toString();
}

String _full(String root) {
  final parts = <String>[];
  for (final path in ['README.md', ..._docPages(root)]) {
    parts.add('# $path\n\n${_read(root, path).trim()}\n');
  }
  return parts.join('\n');
}
