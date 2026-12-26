import 'package:args/args.dart';
import 'package:args/command_runner.dart';

import 'base.dart';
import 'version.dart';

/// Commands that can be run, as `(words, command)`, in registration order.
List<(List<String>, LogspyCommand)> leafCommands(CommandRunner<int> runner) {
  final out = <(List<String>, LogspyCommand)>[];
  void walk(List<String> words, Command<int> command) {
    final path = [...words, command.name];
    if (command is LogspyCommand) {
      out.add((path, command));
    } else {
      command.subcommands.values.toSet().forEach((c) => walk(path, c));
    }
  }

  for (final c in runner.commands.values.toSet()) {
    if (c.name != 'help') walk(const [], c);
  }
  return out;
}

List<Map<String, Object?>> _options(ArgParser parser) => [
  for (final o in parser.options.values)
    if (o.name != 'help' && !o.hide)
      {
        'name': o.name,
        'abbr': o.abbr,
        'type': o.isFlag ? 'flag' : (o.isMultiple ? 'multi' : 'option'),
        'help': o.help,
        'default': o.defaultsTo,
        'allowed': o.allowed,
        'negatable': o.negatable ?? false,
      },
];

/// The whole command line as JSON, read from the parser.
Map<String, Object?> buildSchema(CommandRunner<int> runner) => {
  'name': runner.executableName,
  'version': logspyCliVersion,
  'exitCodes': {for (final e in exitCodeNames.entries) '${e.key}': e.value},
  'globalOptions': _options(runner.argParser),
  'commands': [
    for (final (words, c) in leafCommands(runner))
      {
        'name': words.join(' '),
        'description': c.description,
        'usage': c.invocation,
        'arguments': [
          for (final p in c.positionals)
            {
              'name': p.name,
              'help': p.help,
              'required': p.required,
              'variadic': p.variadic,
              'allowed': p.allowed,
            },
        ],
        'options': _options(c.argParser),
        'passthrough': c.passthrough,
        'exitCodes': c.exitCodes,
      },
  ],
};

/// A node of the command tree for shell completion.
typedef _Node = ({String path, List<String> words});

List<_Node> _nodes(CommandRunner<int> runner) {
  final nodes = <_Node>[];
  List<String> flags(ArgParser p) => [
    for (final o in p.options.values)
      if (!o.hide) '--${o.name}',
  ];

  void walk(String path, Map<String, Command<int>> subs, ArgParser parser) {
    final children = {
      for (final c in subs.values)
        if (c.name != 'help') c.name: c,
    };
    nodes.add((path: path, words: [...children.keys, ...flags(parser)]));
    for (final c in children.values) {
      final next = path.isEmpty ? c.name : '$path ${c.name}';
      if (c is LogspyCommand) {
        nodes.add((
          path: next,
          words: [
            for (final p in c.positionals) ...?p.allowed,
            ...flags(c.argParser),
          ],
        ));
      } else {
        walk(next, c.subcommands, c.argParser);
      }
    }
  }

  walk('', runner.commands, runner.argParser);
  return nodes;
}

String _psQuote(String value) => "'${value.replaceAll("'", "''")}'";

/// The completion script for bash, zsh, fish or powershell.
String completionScript(CommandRunner<int> runner, String shell) {
  final nodes = _nodes(runner);
  if (shell == 'powershell') {
    final entries = [
      for (final n in nodes)
        '        ${_psQuote(n.path)} = @(${n.words.map(_psQuote).join(', ')})',
    ].join('\n');
    return '''
# logspy completion for powershell
Register-ArgumentCompleter -Native -CommandName 'logspy', 'logspy.exe', 'logspy.bat' -ScriptBlock {
    param(\$wordToComplete, \$commandAst, \$cursorPosition)
    \$table = @{
$entries
    }
    \$path = ''
    foreach (\$el in \$commandAst.CommandElements | Select-Object -Skip 1) {
        if (\$el.Extent.EndOffset -ge \$cursorPosition) { break }
        \$word = \$el.Extent.Text
        \$next = if (\$path) { "\$path \$word" } else { \$word }
        if (\$table.ContainsKey(\$next)) { \$path = \$next }
    }
    \$words = \$table[\$path]
    if (-not \$words) { return }
    foreach (\$w in \$words) {
        if (\$w.StartsWith(\$wordToComplete, [System.StringComparison]::OrdinalIgnoreCase)) {
            \$type = if (\$w.StartsWith('-')) { 'ParameterName' } else { 'ParameterValue' }
            [System.Management.Automation.CompletionResult]::new(\$w, \$w, \$type, \$w)
        }
    }
}''';
  }
  if (shell == 'fish') {
    final out = StringBuffer('# logspy completion for fish\n');
    for (final node in nodes) {
      final words = node.path.split(' ').where((w) => w.isNotEmpty).toList();
      final commands = node.words.where((w) => !w.startsWith('--')).toList();
      final condition =
          words.isEmpty
              ? '__fish_use_subcommand'
              : [
                for (final w in words) '__fish_seen_subcommand_from $w',
              ].join('; and ');
      if (commands.isNotEmpty) {
        out.writeln(
          "complete -c logspy -f -n '$condition' -a '${commands.join(' ')}'",
        );
      }
      for (final flag in node.words.where((w) => w.startsWith('--'))) {
        out.writeln(
          "complete -c logspy -n '$condition' -l ${flag.substring(2)}",
        );
      }
    }
    return out.toString().trimRight();
  }
  final cases = [
    for (final n in nodes)
      if (n.path.isNotEmpty)
        '      "${n.path}") words="${n.words.join(' ')}" ;;',
  ].join('\n');
  final paths = [
    for (final n in nodes)
      if (n.path.isNotEmpty) '"${n.path}"',
  ].join('|');
  final body = '''
_logspy() {
  local cur path next word words i
  cur="\${COMP_WORDS[COMP_CWORD]}"
  path=""
  for ((i = 1; i < COMP_CWORD; i++)); do
    word="\${COMP_WORDS[i]}"
    next="\${path:+\$path }\$word"
    case "\$next" in
      $paths) path="\$next" ;;
    esac
  done
  case "\$path" in
$cases
      *) words="${nodes.first.words.join(' ')}" ;;
  esac
  COMPREPLY=(\$(compgen -W "\$words" -- "\$cur"))
}
complete -F _logspy logspy''';
  return shell == 'zsh'
      ? '# logspy completion for zsh\n'
          'autoload -Uz bashcompinit && bashcompinit\n$body'
      : '# logspy completion for bash\n$body';
}

class SchemaCommand extends LogspyCommand {
  SchemaCommand(super.cli, this._runner) {
    addJson('Print JSON. This is the only format.');
  }

  final CommandRunner<int> _runner;

  @override
  String get name => 'schema';

  @override
  String get description =>
      'Describe every command, option and exit code as JSON.';

  @override
  List<int> get exitCodes => const [0, 64];

  @override
  Future<int> execute() async {
    cli.json(buildSchema(_runner));
    return 0;
  }
}

class CompletionCommand extends LogspyCommand {
  CompletionCommand(super.cli, this._runner);

  final CommandRunner<int> _runner;

  @override
  String get name => 'completion';

  @override
  String get description => 'Print a shell completion script.';

  @override
  List<Positional> get positionals => const [
    Positional(
      'shell',
      'The shell.',
      allowed: ['bash', 'zsh', 'fish', 'powershell'],
    ),
  ];

  @override
  List<int> get exitCodes => const [0, 64];

  @override
  Future<int> execute() async {
    cli.io.out.writeln(completionScript(_runner, values.first));
    return 0;
  }
}
