// Keeps Dart/Flutter packages on one shared version, and lets each non-Dart
// SDK under `sdks/` manage its own independent semver.
//
//   dart run tool/version.dart check
//   dart run tool/version.dart set 1.3.0
//   dart run tool/version.dart set-sdk js 0.1.0
//   dart run tool/version.dart set-sdk swift 0.1.0
//   dart run tool/version.dart set-sdk android 0.1.0
//   dart run tool/version.dart set-sdk python 0.1.0
//   dart run tool/version.dart set-sdk go 0.1.0
//   dart run tool/version.dart set-sdk dotnet 0.1.0
//
// `check` fails when Dart package versions drift apart, or when files inside
// an SDK (e.g. `sdks/js`) disagree or lack a valid semver.
// `set` writes the new version to `packages/*` only and turns each
// `## Unreleased` changelog heading into `## <version> - <date>`.
// `set-sdk` updates only the chosen SDK under `sdks/<sdk>`.
import 'dart:io';

const packages = [
  'logspy_core',
  'logspy',
  'logspy_dio',
  'logspy_talker',
  'logspy_logger',
  'logspy_logging',
  'logspy_bloc',
  'logspy_riverpod',
  'logspy_graphql',
  'logspy_grpc',
  'logspy_chopper',
  'logspy_hive',
  'logspy_drift',
  'logspy_mcp',
  'logspy_cli',
];

/// Packages that depend on another one of ours, at the shared version.
const dependencies = {
  'logspy_dio': 'logspy',
  'logspy_talker': 'logspy',
  'logspy_logger': 'logspy',
  'logspy_logging': 'logspy',
  'logspy_bloc': 'logspy',
  'logspy_riverpod': 'logspy',
  'logspy_graphql': 'logspy',
  'logspy_grpc': 'logspy',
  'logspy_chopper': 'logspy',
  'logspy_hive': 'logspy',
  'logspy_drift': 'logspy',
  'logspy_cli': 'logspy_mcp',
};

/// Generated files that hold the version in code, and what each declares.
const versionFiles = {
  'packages/logspy/lib/src/core/version.dart': ('LOGSPY', 'logspyVersion'),
  'packages/logspy_mcp/lib/src/version.dart': ('logspy_mcp', 'logspyMcpVersion'),
  'packages/logspy_cli/lib/src/version.dart': ('logspy_cli', 'logspyCliVersion'),
};

/// Non-Dart SDK manifest files, versioned independently from `packages/*`.
const jsPackageJsonFiles = [
  'sdks/js/packages/core/package.json',
  'sdks/js/packages/web/package.json',
];

const jsVersionFile = 'sdks/js/packages/core/src/version.ts';
const jsVersionPattern = r"export const LOGSPY_JS_VERSION = '([^']+)';";

const swiftVersionFile = 'sdks/swift/Sources/LogSpy/Version.swift';
const swiftVersionPattern = r'public let logspySwiftVersion = "([^"]+)"';

const androidGradleProperties = 'sdks/android/gradle.properties';
const androidVersionPattern = r'^VERSION_NAME=([^\r\n]+)';

const pythonVersionFile = 'sdks/python/src/logspy/version.py';
const pythonVersionPattern = r'LOGSPY_PY_VERSION = "([^"]+)"';

const goVersionFile = 'sdks/go/version.go';
const goVersionPattern = r'const Version = "([^"]+)"';

const dotnetVersionFile = 'sdks/dotnet/src/LogSpy/Version.cs';
const dotnetVersionPattern = r'public const string Value = "([^"]+)";';
const dotnetCsproj = 'sdks/dotnet/src/LogSpy/LogSpy.csproj';
const dotnetCsprojPattern = r'<Version>([^<]+)</Version>';

final _semver = RegExp(r'^\d+\.\d+\.\d+(-[0-9A-Za-z.]+)?(\+[0-9A-Za-z.]+)?$');

void main(List<String> args) {
  if (args.isEmpty) _usage();
  switch (args.first) {
    case 'check':
      exit(_check() ? 0 : 1);
    case 'set':
      if (args.length != 2 || !_semver.hasMatch(args[1])) _usage();
      _set(args[1]);
    case 'set-sdk':
      if (args.length != 3 || !_semver.hasMatch(args[2])) _usage();
      _setSdk(args[1], args[2]);
    default:
      _usage();
  }
}

Never _usage() {
  stderr.writeln(
    'Usage: dart run tool/version.dart check | set <version> | set-sdk <js|swift|android|python|go|dotnet> <version>',
  );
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

  final sdkSummaries = <String>[];

  // JS SDK: all manifests must share one valid semver (independent of Dart).
  final jsCoreFile = File(jsPackageJsonFiles.first);
  if (jsCoreFile.existsSync()) {
    final jsExpected = RegExp(r'"version"\s*:\s*"([^"]+)"')
        .firstMatch(jsCoreFile.readAsStringSync())
        ?.group(1);
    if (jsExpected == null || !_semver.hasMatch(jsExpected)) {
      problems.add('${jsPackageJsonFiles.first} has invalid version $jsExpected');
    } else {
      for (final path in jsPackageJsonFiles) {
        final file = File(path);
        if (!file.existsSync()) continue;
        final v = RegExp(r'"version"\s*:\s*"([^"]+)"')
            .firstMatch(file.readAsStringSync())
            ?.group(1);
        if (v != jsExpected) {
          problems.add('$path is $v, expected $jsExpected');
        }
      }
      final vf = File(jsVersionFile);
      if (vf.existsSync()) {
        final v = RegExp(jsVersionPattern)
            .firstMatch(vf.readAsStringSync())
            ?.group(1);
        if (v != jsExpected) {
          problems.add('$jsVersionFile is $v, expected $jsExpected');
        }
      }
      sdkSummaries.add('js=$jsExpected');
    }
  }

  // Swift SDK: independent valid semver.
  final swiftFile = File(swiftVersionFile);
  if (swiftFile.existsSync()) {
    final v = RegExp(swiftVersionPattern)
        .firstMatch(swiftFile.readAsStringSync())
        ?.group(1);
    if (v == null || !_semver.hasMatch(v)) {
      problems.add('$swiftVersionFile has invalid version $v');
    } else {
      sdkSummaries.add('swift=$v');
    }
  }

  // Android SDK: independent valid semver when added.
  final androidFile = File(androidGradleProperties);
  if (androidFile.existsSync()) {
    final v = RegExp(androidVersionPattern, multiLine: true)
        .firstMatch(androidFile.readAsStringSync())
        ?.group(1);
    if (v == null || !_semver.hasMatch(v)) {
      problems.add('$androidGradleProperties has invalid VERSION_NAME=$v');
    } else {
      sdkSummaries.add('android=$v');
    }
  }

  // Python, Go and .NET SDKs: independent valid semver.
  for (final (name, path, pattern) in [
    ('python', pythonVersionFile, pythonVersionPattern),
    ('go', goVersionFile, goVersionPattern),
    ('dotnet', dotnetVersionFile, dotnetVersionPattern),
  ]) {
    final file = File(path);
    if (!file.existsSync()) continue;
    final v = RegExp(pattern).firstMatch(file.readAsStringSync())?.group(1);
    if (v == null || !_semver.hasMatch(v)) {
      problems.add('$path has invalid version $v');
    } else {
      if (name == 'dotnet' && File(dotnetCsproj).existsSync()) {
        final c = RegExp(dotnetCsprojPattern)
            .firstMatch(File(dotnetCsproj).readAsStringSync())
            ?.group(1);
        if (c != v) problems.add('$dotnetCsproj is $c, expected $v');
      }
      sdkSummaries.add('$name=$v');
    }
  }

  if (problems.isEmpty) {
    final extra = sdkSummaries.isEmpty ? '' : ' (SDKs: ${sdkSummaries.join(', ')})';
    stdout.writeln('All Dart packages are on $expected.$extra');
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
  stdout.writeln('Set every Dart package to $version. Review the changelogs.');
}

void _setSdk(String sdk, String version) {
  switch (sdk) {
    case 'js':
      for (final path in jsPackageJsonFiles) {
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
      final vf = File(jsVersionFile);
      if (vf.existsSync()) {
        vf.writeAsStringSync("export const LOGSPY_JS_VERSION = '$version';\n");
      }
      stdout.writeln('Set JS SDK to $version.');
    case 'swift':
      final file = File(swiftVersionFile);
      if (!file.existsSync()) {
        stderr.writeln('Missing $swiftVersionFile');
        exit(1);
      }
      file.writeAsStringSync('public let logspySwiftVersion = "$version"\n');
      stdout.writeln('Set Swift SDK to $version.');
    case 'android':
      final file = File(androidGradleProperties);
      if (!file.existsSync()) {
        stderr.writeln('Missing $androidGradleProperties');
        exit(1);
      }
      final text = file.readAsStringSync();
      file.writeAsStringSync(
        text.replaceFirst(
          RegExp(androidVersionPattern, multiLine: true),
          'VERSION_NAME=$version',
        ),
      );
      stdout.writeln('Set Android SDK to $version.');
    case 'python':
      _rewrite(pythonVersionFile, pythonVersionPattern,
          'LOGSPY_PY_VERSION = "$version"');
      stdout.writeln('Set Python SDK to $version.');
    case 'go':
      _rewrite(goVersionFile, goVersionPattern, 'const Version = "$version"');
      stdout.writeln('Set Go SDK to $version.');
    case 'dotnet':
      _rewrite(dotnetVersionFile, dotnetVersionPattern,
          'public const string Value = "$version";');
      _rewrite(
          dotnetCsproj, dotnetCsprojPattern, '<Version>$version</Version>');
      stdout.writeln('Set .NET SDK to $version.');
    default:
      stderr.writeln(
        'Unknown SDK "$sdk". Expected js, swift, android, python, go, or dotnet.',
      );
      exit(64);
  }
}

void _rewrite(String path, String pattern, String replacement) {
  final file = File(path);
  if (!file.existsSync()) {
    stderr.writeln('Missing $path');
    exit(1);
  }
  file.writeAsStringSync(
    file.readAsStringSync().replaceFirst(RegExp(pattern), replacement),
  );
}
