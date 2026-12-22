// Embeds the repository's skills in lib/src/skills.g.dart, so that
// `logspy agent install` can copy them from a pub install.
//
//   dart run tool/gen_skills.dart          write the file
//   dart run tool/gen_skills.dart --check  exit 1 if it is out of date
import 'dart:convert';
import 'dart:io';

String generate(Directory skills) {
  final names = [
    for (final d in skills.listSync().whereType<Directory>())
      if (File('${d.path}/SKILL.md').existsSync())
        d.uri.pathSegments.lastWhere((s) => s.isNotEmpty),
  ]..sort();
  final out = StringBuffer(
    '// Written by tool/gen_skills.dart from skills/. Do not edit.\n\n'
    '/// Skill name to SKILL.md text.\n'
    'const Map<String, String> logspySkills = {\n',
  );
  for (final name in names) {
    final text = File(
      '${skills.path}/$name/SKILL.md',
    ).readAsStringSync().replaceAll('\r\n', '\n');
    final literal = jsonEncode(text).replaceAll(r'$', r'\$');
    out.writeln("  '$name':\n      $literal,");
  }
  out.writeln('};');
  return out.toString();
}

void main(List<String> args) {
  final package = File(Platform.script.toFilePath()).parent.parent;
  final target = File('${package.path}/lib/src/skills.g.dart');
  final wanted = generate(Directory('${package.path}/../../skills'));
  if (args.contains('--check')) {
    if (target.existsSync() && target.readAsStringSync() == wanted) return;
    stderr.writeln('skills.g.dart is out of date.');
    exit(1);
  }
  target.writeAsStringSync(wanted);
}
