// Keeps every LOGSPY package on one shared version.
//
//   dart run tool/version.dart check
//   dart run tool/version.dart set 1.1.0
//
// `check` fails when a package version, an add-on's dependency on `logspy`,
// `version.dart`, or a changelog heading disagrees with the others.
// `set` writes the new version everywhere and turns each `## Unreleased`
// changelog heading into `## <version> - <date>`.
import 'dart:io';

const packages = [
  'logspy',
  'logspy_dio',
  'logspy_talker',
  'logspy_mcp',
  'logspy_cli',
];

/// Packages that depend on another one of ours, at the shared version.
const dependencies = {
  'logspy_dio': 'logspy',
  'logspy_talker': 'logspy',
  'logspy_cli': 'logspy_mcp',
};

/// Generated files that hold the version in code, and what each declares.
const versionFiles = {
  'packages/logspy/lib/src/core/version.dart': ('LOGSPY', 'logspyVersion'),
  'packages/logspy_mcp/lib/src/version.dart': ('logspy_mcp', 'logspyMcpVersion'),
  'packages/logspy_cli/lib/src/version.dart': ('logspy_cli', 'logspyCliVersion'),
};

/// Optional multi-stack SDK manifests synced when present in the monorepo.
const sdkJsonVersions = [
  'sdks/js/packages/core/package.json',
  'sdks/js/packages/web/package.json',
];

const sdkPatternVersions = <(String, String, String)>[
  (
    'sdks/js/packages/core/src/version.ts',
    r"(export const LOGSPY_JS_VERSION = ')[^']+(';\s*)",
    "export const LOGSPY_JS_VERSION = '{version}';",
  ),
  (
    'sdks/swift/Sources/LogSpy/Version.swift',
    r'(public let logspySwiftVersion = ")[^"]+(")',
    'public let logspySwiftVersion = "{version}"',
  ),
  (
    'sdks/android/gradle.properties',
    r'(^VERSION_NAME=)[^\r\n]+',
    'VERSION_NAME={version}',
  ),
];

final _semver = RegExp(r'^\d+\.\d+\.\d+(-[0-9A-Za-z.]+)?(\+[0-9A-Za-z.]+)?$');

void main(List<String> args) {
  if (args.isEmpty) _usage();
  switch (args.first) {
    case 'check':
      exit(_check() ? 0 : 1);
    case 'set':
      if (args.length != 2 || !_semver.hasMatch(args[1])) _usage();
      _set(args[1]);
    default:
      _usage();
  }
}

Never _usage() {
  stderr.writeln('Usage: dart run tool/version.dart check | set <version>');
  exit(64);
}

String _pubspec(String pkg) => 'packages/$pkg/pubspec.yaml';
String _changelog(String pkg) => 'packages/$pkg/CHANGELOG.md';

String _versionOf(String pkg) {
  final text = File(_pubspec(pkg)).readAsStringSync();
  final match = RegExp(r'^version:\s*(\S+)', multiLine: true).firstMatch(text);
  if (match == null) throw StateError('No version in ${_pubspec(pkg)}');
  return match.group(1)!;
}

bool _check() {
  final problems = <String>[];
  final expected = _versionOf('logspy');
  for (final pkg in packages) {
    final v = _versionOf(pkg);
    if (v != expected) problems.add('$pkg is $v, logspy is $expected');
    final log = File(_changelog(pkg));
    if (!log.existsSync()) {
      problems.add('$pkg has no CHANGELOG.md');
    } else {
      final text = log.readAsStringSync();
      final plain = expected.split('+').first;
      if (!text.contains('## $plain') && !text.contains('## Unreleased')) {
        problems.add('$pkg CHANGELOG.md has no "## $plain" heading');
      }
    }
  }
  for (final MapEntry(key: pkg, value: on) in dependencies.entries) {
    final text = File(_pubspec(pkg)).readAsStringSync();
    final dep = RegExp('^\\s+$on:\\s*\\^?(\\S+)', multiLine: true)
        .firstMatch(text)
        ?.group(1);
    if (dep != expected.split('+').first) {
      problems.add('$pkg depends on $on $dep, expected ^$expected');
    }
  }
  for (final path in versionFiles.keys) {
    if (!File(path).readAsStringSync().contains("'$expected'")) {
      problems.add('$path does not say $expected');
    }
  }
  for (final path in sdkJsonVersions) {
    final file = File(path);
    if (!file.existsSync()) continue;
    final match = RegExp(r'"version"\s*:\s*"([^"]+)"')
        .firstMatch(file.readAsStringSync());
    if (match?.group(1) != expected) {
      problems.add('$path is ${match?.group(1)}, logspy is $expected');
    }
  }
  for (final (path, pattern, _) in sdkPatternVersions) {
    final file = File(path);
    if (!file.existsSync()) continue;
    final text = file.readAsStringSync();
    if (!RegExp(pattern, multiLine: true).hasMatch(text)) {
      problems.add('$path is missing a version declaration');
    } else if (!text.contains(expected)) {
      problems.add('$path does not say $expected');
    }
  }
  if (problems.isEmpty) {
    stdout.writeln('All packages are on $expected.');
    return true;
  }
  for (final p in problems) {
    stderr.writeln('version drift: $p');
  }
  return false;
}

void _set(String version) {
  final plain = version.split('+').first;
  final today = DateTime.now().toIso8601String().substring(0, 10);
  for (final pkg in packages) {
    final file = File(_pubspec(pkg));
    var text = file.readAsStringSync().replaceFirst(
          RegExp(r'^version:\s*\S+', multiLine: true),
          'version: $version',
        );
    if (dependencies[pkg] case final on?) {
      text = text.replaceAllMapped(
        RegExp('^(\\s+$on:\\s*)\\^?\\S+', multiLine: true),
        (m) => '${m.group(1)}^$plain',
      );
    }
    file.writeAsStringSync(text);
    final log = File(_changelog(pkg));
    if (log.existsSync()) {
      final body = log.readAsStringSync();
      if (body.contains('## Unreleased')) {
        log.writeAsStringSync(
          body.replaceFirst('## Unreleased', '## $version - $today'),
        );
      } else if (!body.contains('## $version')) {
        log.writeAsStringSync(
          body.replaceFirst(
            RegExp(r'^## ', multiLine: true),
            '## $version - $today\n\n- Version bump to match the other LOGSPY packages.\n\n## ',
          ),
        );
      }
    }
  }
  versionFiles.forEach((path, declares) {
    final (name, constant) = declares;
    File(path).writeAsStringSync(
      '/// The $name version. Written by `tool/version.dart`; do not edit.\n'
      "const String $constant = '$version';\n",
    );
  });
  for (final path in sdkJsonVersions) {
    final file = File(path);
    if (!file.existsSync()) continue;
    final text = file.readAsStringSync();
    file.writeAsStringSync(
      text.replaceFirst(
        RegExp(r'"version"\s*:\s*"[^"]+"'),
        '"version": "$version"',
      ),
    );
  }
  for (final (path, pattern, template) in sdkPatternVersions) {
    final file = File(path);
    if (!file.existsSync()) continue;
    final text = file.readAsStringSync();
    file.writeAsStringSync(
      text.replaceFirst(
        RegExp(pattern, multiLine: true),
        template.replaceAll('{version}', version),
      ),
    );
  }
  stdout.writeln('Set every package to $version. Review the changelogs.');
}
