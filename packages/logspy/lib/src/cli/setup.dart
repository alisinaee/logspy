import 'dart:io';

import 'package:args/args.dart';

import 'plist_edit.dart';
import 'server_address.dart';
import 'xml_edit.dart';

/// What a plan line means.
enum PlanKind {
  /// Already fine (`✓`).
  ok,

  /// Will be added (`+`).
  add,

  /// Needs attention and counts as missing (`!`).
  missing,

  /// A warning that does not count as missing (`!`).
  warning,

  /// Something optional that is not used yet (`!`). Does not count as missing.
  hint,

  /// A plain note.
  note,
}

/// One line of the setup output.
class PlanLine {
  /// Creates a line.
  const PlanLine(this.kind, this.text);

  /// What the line means.
  final PlanKind kind;

  /// The text, without the symbol.
  final String text;

  /// The line as printed, with its symbol.
  String get printed {
    switch (kind) {
      case PlanKind.ok:
        return '✓ $text';
      case PlanKind.add:
        return '+ $text';
      case PlanKind.missing:
      case PlanKind.warning:
      case PlanKind.hint:
        return '! $text';
      case PlanKind.note:
        return '  $text';
    }
  }
}

/// A group of lines for one platform.
class PlanSection {
  /// Creates a section.
  PlanSection(this.title);

  /// The platform title.
  final String title;

  /// The lines in print order.
  final List<PlanLine> lines = [];
}

/// A file that setup will write.
class FileChange {
  /// Creates a change.
  const FileChange(this.relPath, this.path, this.content, {required this.isNew});

  /// Path relative to the project, with `/`.
  final String relPath;

  /// Absolute path.
  final String path;

  /// The full new content.
  final String content;

  /// True when the file does not exist yet.
  final bool isNew;
}

/// Everything setup found and would change.
class SetupPlan {
  /// The sections in print order.
  final List<PlanSection> sections = [];

  /// Files to write.
  final List<FileChange> changes = [];

  /// True when something is missing: a planned edit or a missing item.
  bool get hasMissing =>
      changes.isNotEmpty || sections.any((s) => s.lines.any((l) => l.kind == PlanKind.missing));

  /// The optional things that are not used yet.
  List<PlanLine> get hintLines => [
        for (final s in sections)
          for (final l in s.lines)
            if (l.kind == PlanKind.hint) l,
      ];

  /// The planned edits and missing items only.
  List<PlanLine> get missingLines => [
        for (final s in sections)
          for (final l in s.lines)
            if (l.kind == PlanKind.add || l.kind == PlanKind.missing) l,
      ];
}

/// The text of the iOS local network usage description.
const String localNetworkDescription = 'Connects to the LOGSPY debug server on your network.';

typedef _Result = (String, String?);

/// Collects the edits for one file.
class _FileEditor {
  _FileEditor(String projectDir, this.relPath, this.section, {String? fallback})
      : path = '$projectDir${Platform.pathSeparator}'
            '${relPath.replaceAll('/', Platform.pathSeparator)}' {
    final f = File(path);
    exists = f.existsSync();
    original = exists ? f.readAsStringSync() : (fallback ?? '');
    content = original;
  }

  final String relPath;
  final String path;
  final PlanSection section;
  late final bool exists;
  late final String original;
  late String content;

  void xmlStep(String done, String adding, XmlEdit Function(String) op) =>
      _apply(done, adding, (c) {
        final r = op(c);
        return (r.content, r.problem);
      });

  void plistStep(String done, String adding, PlistEdit Function(String) op) =>
      _apply(done, adding, (c) {
        final r = op(c);
        return (r.content, r.problem);
      });

  void _apply(String done, String adding, _Result Function(String) op) {
    final (next, problem) = op(content);
    if (problem != null) {
      section.lines.add(PlanLine(PlanKind.missing, '$relPath: $problem'));
    } else if (next == content) {
      section.lines.add(PlanLine(PlanKind.ok, '$relPath: $done'));
    } else {
      section.lines.add(PlanLine(PlanKind.add, '$relPath: $adding'));
      content = next;
    }
  }

  FileChange? change() =>
      content == original && exists ? null : FileChange(relPath, path, content, isNew: !exists);
}

/// Plans the platform file edits and project checks for [projectDir].
///
/// Reads files but never writes. Used by both setup and doctor.
SetupPlan planSetup(
  String projectDir, {
  ServerAddress? server,
  bool ssl = false,
}) {
  final plan = SetupPlan();
  final sep = Platform.pathSeparator;
  bool dirExists(String rel) =>
      Directory('$projectDir$sep${rel.replaceAll('/', sep)}').existsSync();

  void commit(_FileEditor e) {
    final c = e.change();
    if (c != null) plan.changes.add(c);
  }

  // Android
  if (dirExists('android')) {
    final s = PlanSection('Android');
    plan.sections.add(s);
    final main = _FileEditor(projectDir, 'android/app/src/main/AndroidManifest.xml', s);
    String? mainCleartext;
    if (!main.exists) {
      s.lines.add(PlanLine(PlanKind.missing, '${main.relPath} not found, is this a Flutter app?'));
    } else {
      main.xmlStep('INTERNET permission', 'add INTERNET permission', ensureInternetPermission);
      mainCleartext = cleartextValue(main.content);
      if (mainCleartext == 'true') {
        s.lines.add(PlanLine(
            PlanKind.warning,
            '${main.relPath}: usesCleartextTraffic is true, so release '
            'builds allow plain http. Move it to the debug and profile '
            'manifests.'));
      }
      commit(main);
    }
    for (final variant in ['debug', 'profile']) {
      final e = _FileEditor(
        projectDir,
        'android/app/src/$variant/AndroidManifest.xml',
        s,
        fallback: standardVariantManifest(),
      );
      final value = cleartextValue(e.content);
      if (value != null && isManifestReference(value)) {
        s.lines.add(PlanLine(
            PlanKind.warning,
            '${e.relPath}: usesCleartextTraffic is $value, left unchanged. '
            'Check that it is true in $variant builds.'));
      } else {
        e.xmlStep(
          'usesCleartextTraffic for $variant builds',
          '${e.exists ? 'add' : 'create file with'} '
              'usesCleartextTraffic="true" ($variant builds only)',
          ensureCleartext,
        );
        if (mainCleartext != null && mainCleartext != 'true') {
          e.xmlStep(
            'tools:replace for usesCleartextTraffic',
            'add tools:replace="android:usesCleartextTraffic" '
                '(the main manifest sets it too)',
            ensureCleartextReplace,
          );
        }
      }
      commit(e);
    }
  }

  // iOS
  if (dirExists('ios')) {
    final s = PlanSection('iOS');
    plan.sections.add(s);
    final e = _FileEditor(projectDir, 'ios/Runner/Info.plist', s);
    if (!e.exists) {
      s.lines.add(PlanLine(PlanKind.missing, '${e.relPath} not found'));
    } else {
      _applyAtsEdits(e, withUsageDescription: true);
      if (server != null && !ssl && server.isNamedHost && !_allowsArbitraryLoads(e.content)) {
        e.plistStep(
          'NSExceptionDomains for ${server.host}',
          'add NSExceptionDomains > ${server.host} (allow plain http)',
          (c) => ensurePlistValue(
            c,
            [
              'NSAppTransportSecurity',
              'NSExceptionDomains',
              server.host,
              'NSExceptionAllowsInsecureHTTPLoads',
            ],
            '<true/>',
          ),
        );
        s.lines.add(const PlanLine(
            PlanKind.warning,
            'Info.plist is shared by release builds, so the plain http '
            'exception for this host ships in release too. Remove it before '
            'you publish, or use --ssl.'));
      }
      commit(e);
    }
  }

  // macOS
  if (dirExists('macos')) {
    final s = PlanSection('macOS');
    plan.sections.add(s);
    for (final name in ['DebugProfile', 'Release']) {
      final e = _FileEditor(projectDir, 'macos/Runner/$name.entitlements', s);
      if (!e.exists) {
        s.lines.add(PlanLine(PlanKind.missing, '${e.relPath} not found'));
        continue;
      }
      e.plistStep(
        'com.apple.security.network.client',
        'add com.apple.security.network.client',
        (c) => ensurePlistValue(c, ['com.apple.security.network.client'], '<true/>'),
      );
      commit(e);
    }
    final info = _FileEditor(projectDir, 'macos/Runner/Info.plist', s);
    if (!info.exists) {
      s.lines.add(PlanLine(PlanKind.missing, '${info.relPath} not found'));
    } else {
      _applyAtsEdits(info, withUsageDescription: false);
      commit(info);
    }
  }

  // Platforms without file changes
  if (dirExists('web')) {
    plan.sections.add(PlanSection('Web')
      ..lines.add(const PlanLine(
          PlanKind.note,
          'No file changes. When the app is served over https, the LOGSPY '
          'server must use https/wss (pass --ssl).')));
  }
  if (dirExists('windows')) {
    plan.sections.add(PlanSection('Windows')
      ..lines.add(const PlanLine(PlanKind.note, 'No file changes needed.')));
  }
  if (dirExists('linux')) {
    plan.sections.add(
        PlanSection('Linux')..lines.add(const PlanLine(PlanKind.note, 'No file changes needed.')));
  }

  plan.sections.add(_checkProject(projectDir));
  return plan;
}

void _applyAtsEdits(_FileEditor e, {required bool withUsageDescription}) {
  if (withUsageDescription) {
    e.plistStep(
      'NSLocalNetworkUsageDescription',
      'add NSLocalNetworkUsageDescription',
      (c) => ensurePlistValue(
        c,
        ['NSLocalNetworkUsageDescription'],
        plistString(localNetworkDescription),
        replaceExisting: false,
      ),
    );
  }
  // iOS 10+ and macOS 10.12+ ignore NSAllowsArbitraryLoads as soon as
  // NSAllowsLocalNetworking is present, so adding it would block the app's
  // own http traffic.
  if (_allowsArbitraryLoads(e.content)) {
    e.section.lines.add(PlanLine(
        PlanKind.ok, '${e.relPath}: plain http already allowed by NSAllowsArbitraryLoads'));
    return;
  }
  e.plistStep(
    'NSAllowsLocalNetworking',
    'add NSAppTransportSecurity > NSAllowsLocalNetworking',
    (c) => ensurePlistValue(
      c,
      ['NSAppTransportSecurity', 'NSAllowsLocalNetworking'],
      '<true/>',
    ),
  );
}

/// Whether `NSAllowsArbitraryLoads` is true and in effect: any of the newer,
/// narrower keys makes the OS ignore it.
bool _allowsArbitraryLoads(String plist) {
  const ats = 'NSAppTransportSecurity';
  return plistHas(plist, [ats, 'NSAllowsArbitraryLoads'], '<true/>') &&
      ![
        'NSAllowsLocalNetworking',
        'NSAllowsArbitraryLoadsForMedia',
        'NSAllowsArbitraryLoadsInWebContent',
      ].any((key) => plistHas(plist, [ats, key]));
}

PlanSection _checkProject(String projectDir) {
  final s = PlanSection('Project');
  final sep = Platform.pathSeparator;
  final pubspec = File('$projectDir${sep}pubspec.yaml');
  if (!pubspec.existsSync()) {
    s.lines.add(const PlanLine(
        PlanKind.missing,
        'pubspec.yaml not found. Run this in your Flutter app folder or '
        'pass --project-dir.'));
  } else if (_pubspecHasLogspy(pubspec.readAsStringSync())) {
    s.lines.add(const PlanLine(PlanKind.ok, 'pubspec.yaml lists logspy'));
  } else {
    s.lines.add(const PlanLine(
        PlanKind.missing, 'pubspec.yaml does not list logspy. Run: flutter pub add logspy'));
  }
  final main = File('$projectDir${sep}lib${sep}main.dart');
  final unused = _unusedParts(Directory('$projectDir${sep}lib'));
  // Shown with the lines that start LOGSPY, so all are added in one go.
  final partLines = [for (final p in unused) PlanLine(PlanKind.note, '  ${p.line}')];
  if (!main.existsSync()) {
    s.lines
      ..add(const PlanLine(PlanKind.missing,
          'lib/main.dart not found. Start LOGSPY with LogSpy.run or LogSpy.init.'))
      ..addAll(partLines);
  } else {
    final text = main.readAsStringSync();
    if (text.contains('LogSpy.run') || text.contains('LogSpy.init')) {
      s.lines.add(const PlanLine(PlanKind.ok, 'lib/main.dart starts LOGSPY'));
      final binding = text.indexOf('ensureInitialized(');
      final run = text.indexOf('LogSpy.run(');
      if (binding >= 0 && run >= 0 && binding < run) {
        s.lines.add(const PlanLine(
          PlanKind.warning,
          'lib/main.dart calls ensureInitialized() before LogSpy.run. Move it inside '
          'LogSpy.run, or print() calls from taps are not captured.',
        ));
      }
      for (final p in unused) {
        s.lines.add(PlanLine(PlanKind.hint, '${p.without} Add to your MaterialApp: ${p.line}'));
      }
    } else {
      s.lines
        ..add(const PlanLine(
            PlanKind.missing, 'lib/main.dart does not start LOGSPY. Add these lines:'))
        ..add(const PlanLine(PlanKind.note, "  import 'package:logspy/logspy.dart';"))
        ..add(const PlanLine(
            PlanKind.note, '  void main() => LogSpy.run(() => runApp(const MyApp()));'))
        ..addAll(partLines);
    }
  }
  return s;
}

/// An optional line of the app's own code.
class _Part {
  const _Part(this.use, this.without, this.line);

  /// Matches code that already has it.
  final String use;
  final String without;
  final String line;
}

const List<_Part> _parts = [
  _Part(
    r'\bLogSpy\.(overlay|wrapBuilder)\b|\bLogSpyViewer\b|\bLogSpyOverlay\b',
    'Nothing in lib/ uses LogSpy.overlay, which gives the button and the viewer on the device.',
    'builder: LogSpy.overlay,',
  ),
  _Part(
    r'\bLogSpy\.(navigatorObserver|createNavigatorObserver)\b|\bLogSpyNavigatorObserver\b',
    'Nothing in lib/ uses LogSpy.navigatorObserver, which records the pages.',
    'navigatorObservers: [LogSpy.navigatorObserver],',
  ),
];

/// The [_parts] that no Dart file under [lib] uses. Stops as soon as all are
/// found, and does not follow links.
List<_Part> _unusedParts(Directory lib) {
  final unused = [..._parts];
  final folders = [lib];
  final comments = RegExp(r'^\s*//.*$', multiLine: true);
  while (folders.isNotEmpty && unused.isNotEmpty) {
    try {
      for (final e in folders.removeLast().listSync(followLinks: false)) {
        if (e is Directory) folders.add(e);
        if (e is! File || !e.path.endsWith('.dart')) continue;
        final code = e.readAsStringSync().replaceAll(comments, '');
        unused.removeWhere((p) => RegExp(p.use).hasMatch(code));
        if (unused.isEmpty) break;
      }
    } on FileSystemException {
      // A folder or file that cannot be read only leaves a hint in place.
    }
  }
  return unused;
}

bool _pubspecHasLogspy(String text) {
  var inDeps = false;
  for (final line in text.split(RegExp(r'\r?\n'))) {
    if (line.trim().isEmpty || line.trimLeft().startsWith('#')) continue;
    if (!line.startsWith(' ') && !line.startsWith('\t')) {
      inDeps = RegExp(r'^dependencies\s*:').hasMatch(line);
      continue;
    }
    if (inDeps && RegExp(r'^\s+logspy\s*:').hasMatch(line)) return true;
  }
  return false;
}

const String _usage = '''
Usage: dart run logspy:setup [options]

Prepares the platform files so LOGSPY can reach your debug server.
''';

/// Runs `dart run logspy:setup`. Returns the exit code.
///
/// [out] receives all output. [projectDir] is the default project folder
/// (`--project-dir` wins). [environment], [hasTerminal] and [readLine] default
/// to the real process values and exist so tests can run without a process.
Future<int> runSetup(
  List<String> args, {
  StringSink? out,
  String? projectDir,
  Map<String, String>? environment,
  bool? hasTerminal,
  String? Function()? readLine,
}) async {
  final sink = out ?? stdout;
  final env = environment ?? Platform.environment;
  final parser = ArgParser()
    ..addOption('server', help: 'LOGSPY server, host:port (or env LOGSPY_SERVER).')
    ..addFlag('ssl', negatable: false, help: 'The server uses https/wss.')
    ..addFlag('yes', abbr: 'y', negatable: false, help: 'Apply without asking.')
    ..addFlag('check',
        negatable: false, help: 'Only report what is missing. Exit 1 if anything is.')
    ..addOption('project-dir', help: 'Flutter app folder. Default: current.')
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show this help.');
  final ArgResults res;
  try {
    res = parser.parse(args);
  } on FormatException catch (e) {
    sink
      ..writeln(e.message)
      ..writeln(_usage)
      ..writeln(parser.usage);
    return 64;
  }
  if (res['help'] as bool) {
    sink
      ..writeln(_usage)
      ..writeln(parser.usage);
    return 0;
  }

  final dir = (res['project-dir'] as String?) ?? projectDir ?? Directory.current.path;
  final serverText = (res['server'] as String?) ?? env['LOGSPY_SERVER'];
  ServerAddress? server;
  if (serverText != null && serverText.trim().isNotEmpty) {
    server = ServerAddress.tryParse(serverText);
    if (server == null) {
      sink.writeln('! Not a valid server address. Use host:port, for example '
          '192.168.1.4:6752');
      return 64;
    }
  }
  final ssl = res['ssl'] as bool || (server?.secure ?? false);
  if (!Directory(dir).existsSync()) {
    sink.writeln('! Folder not found: $dir');
    return 64;
  }

  final check = res['check'] as bool;
  final yes = res['yes'] as bool;
  final interactive = hasTerminal ?? stdin.hasTerminal;

  final plan = planSetup(dir, server: server, ssl: ssl);
  for (final s in plan.sections) {
    sink.writeln(s.title);
    for (final l in s.lines) {
      sink.writeln('  ${l.printed}');
    }
  }

  final runLine = _runLine(server, ssl);
  final missing = plan.hasMissing;

  if (check || (!yes && !interactive)) {
    sink.writeln('');
    if (missing) {
      sink.writeln('Missing items found.');
      if (!check) {
        sink.writeln('No terminal to ask on, so nothing was written. '
            'Run `dart run logspy:setup --yes` to apply the + lines.');
      }
    } else if (plan.hintLines.isNotEmpty) {
      sink.writeln('Nothing is missing. The ! lines about your code are optional.');
    } else {
      sink.writeln('Everything is in place.');
    }
    sink.writeln(runLine);
    return missing ? 1 : 0;
  }

  if (plan.changes.isEmpty) {
    sink
      ..writeln('')
      ..writeln('Nothing to change.')
      ..writeln(runLine);
    return 0;
  }

  if (!yes) {
    sink
      ..writeln('')
      ..write('Apply these changes? [y/N] ');
    final answer = (readLine ?? stdin.readLineSync)()?.trim().toLowerCase();
    if (answer != 'y' && answer != 'yes') {
      sink
        ..writeln('')
        ..writeln('Nothing was written.');
      return 1;
    }
  }

  var failed = false;
  for (final c in plan.changes) {
    try {
      final f = File(c.path);
      f.parent.createSync(recursive: true);
      f.writeAsStringSync(c.content);
      sink.writeln('✓ ${c.isNew ? 'created' : 'updated'} ${c.relPath}');
    } on FileSystemException catch (e) {
      failed = true;
      sink.writeln('! could not write ${c.relPath}: ${e.message}');
    }
  }
  sink
    ..writeln('')
    ..writeln(runLine);
  return failed ? 1 : 0;
}

String _runLine(ServerAddress? server, bool ssl) {
  const run = 'Run: flutter run --dart-define=LOGSPY_ENABLED=true';
  if (server == null) {
    return '$run\n'
        'To watch it in a browser too, start a server and add '
        '--dart-define=LOGSPY_SERVER=<host:port>';
  }
  return '$run --dart-define=LOGSPY_SERVER=${server.hostPort}'
      '${ssl ? ' --dart-define=LOGSPY_SSL=true' : ''}';
}
