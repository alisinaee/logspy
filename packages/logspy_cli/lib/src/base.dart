import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:logspy_mcp/client.dart';

import 'config.dart';
import 'io.dart';

/// Exit codes and what they mean.
const exitCodeNames = {
  0: 'ok',
  1: 'failed',
  2: 'not found',
  3: 'timeout',
  64: 'usage',
};

/// State shared by the commands of one run.
class Cli {
  Cli(this.io);

  final CliIo io;

  /// Values of the global options.
  String? serverOption;
  bool sslOption = false;
  bool noColor = false;

  LogspyClient? _client;
  String? _password;
  final List<String> _secrets = [];

  String? _env(String key) {
    final v = io.env[key];
    return v == null || v.isEmpty ? null : v;
  }

  File? get configFile => Config.file(io.env, isWindows: io.isWindows);

  Config savedConfig() {
    try {
      return Config.load(configFile);
    } on Exception {
      note('Ignoring the unreadable config file ${configFile?.path}.');
      return Config();
    }
  }

  /// `--server`, then `LOGSPY_SERVER`, then the saved default.
  ({String? server, bool ssl}) resolveServer() {
    final given = serverOption ?? _env('LOGSPY_SERVER');
    if (given != null) return (server: given.trim(), ssl: sslOption);
    final saved = savedConfig();
    return (server: saved.server, ssl: sslOption || saved.ssl);
  }

  /// The client for the chosen server, opened once.
  LogspyClient get client {
    final opened = _client;
    if (opened != null) return opened;
    final (:server, :ssl) = resolveServer();
    if (server == null || server.isEmpty) {
      throw UsageException(
        'No server. Pass --server host:port, set LOGSPY_SERVER, or save one '
            'with `logspy use host:port`.',
        '',
      );
    }
    _password = _env('LOGSPY_PASSWORD');
    final secret = _env('LOGSPY_SECRET');
    _secrets.addAll([
      if (_password != null) _password!,
      if (secret != null) secret,
    ]);
    return _client = LogspyClient(
      server: server,
      ssl: ssl,
      password: _password,
      roomSecret: secret,
      idleTimeout: const Duration(days: 365),
      readyTimeout: const Duration(seconds: 3),
      onPasswordNeeded: () async {
        if (!io.inputIsTerminal) return null;
        io.err.write('Server password: ');
        final typed = io.readSecret();
        io.err.writeln();
        if (typed != null && typed.isNotEmpty) _secrets.add(typed);
        return typed;
      },
    );
  }

  Future<void> close() async {
    await _client?.close();
    _client = null;
  }

  bool get color =>
      io.outIsTerminal && !noColor && (io.env['NO_COLOR'] ?? '').isEmpty;

  /// Wraps already sanitised text in an ANSI color, on a color terminal.
  String paint(String code, String text) =>
      color ? '\x1B[${code}m$text\x1B[0m' : text;

  /// Writes a result line to stdout. Control codes are removed.
  void line([String text = '', String? code]) {
    final safe = sanitize(text);
    io.out.writeln(code == null ? safe : paint(code, safe));
  }

  /// Writes a result as one line of JSON.
  void json(Object? value) => io.out.writeln(jsonEncode(sanitizeJson(value)));

  /// Writes to stderr, with secrets hidden.
  void note(String text) {
    var safe = redact(sanitize(text));
    for (final s in _secrets) {
      if (s.length >= 3) safe = safe.replaceAll(s, '***');
    }
    io.err.writeln(safe);
  }

  /// Asks a yes or no question. False without a terminal.
  bool confirm(String question) {
    if (!io.inputIsTerminal) {
      note('$question Run again with --yes; there is no terminal to ask on.');
      return false;
    }
    io.err.write('${sanitize(question)} [y/N] ');
    final answer = io.readLine()?.trim().toLowerCase();
    return answer == 'y' || answer == 'yes';
  }
}

/// A positional argument. The parser only takes what these declare.
class Positional {
  const Positional(
    this.name,
    this.help, {
    this.required = true,
    this.variadic = false,
    this.allowed,
  });

  final String name;
  final String help;
  final bool required;
  final bool variadic;
  final List<String>? allowed;

  String get usage {
    final label = allowed?.join('|') ?? name;
    final dots = variadic ? '...' : '';
    return required ? '<$label$dots>' : '[$label$dots]';
  }
}

/// Base of every `logspy` command.
abstract class LogspyCommand extends Command<int> {
  LogspyCommand(this.cli);

  final Cli cli;

  /// Positional arguments, in order.
  List<Positional> get positionals => const [];

  /// Exit codes this command can return.
  List<int> get exitCodes => const [0, 1, 64];

  /// True for commands that hand their arguments to another program.
  bool get passthrough => false;

  @override
  String get invocation => [
    'logspy',
    if (parent != null) parent!.name,
    name,
    for (final p in positionals) p.usage,
    if (argParser.options.length > 1 || passthrough) '[options]',
  ].join(' ');

  @override
  void printUsage() => cli.io.out.writeln(usage);

  /// Adds the `--json` flag.
  void addJson([String help = 'Print JSON with stable field names.']) =>
      argParser.addFlag('json', negatable: false, help: help);

  bool flag(String name) => argResults!.flag(name);
  String? option(String name) => argResults!.option(name);

  bool get asJson => argParser.options.containsKey('json') && flag('json');

  /// A whole number option of at least 1.
  int number(String name) {
    final v = int.tryParse(option(name)!);
    if (v == null || v < 1) usageException('--$name must be 1 or more.');
    return v;
  }

  /// The positional values, checked against [positionals].
  late final List<String> values;

  @override
  Future<int> run() async {
    values = argResults!.rest;
    if (!passthrough) {
      final declared = positionals;
      final needed = declared.where((p) => p.required).length;
      if (values.length < needed) {
        usageException('Missing ${declared[values.length].usage}.');
      }
      if (values.length > declared.length &&
          !(declared.isNotEmpty && declared.last.variadic)) {
        usageException('Unexpected argument "${values[declared.length]}".');
      }
      for (var i = 0; i < values.length && i < declared.length; i++) {
        final allowed = declared[i].allowed;
        if (allowed != null && !allowed.contains(values[i])) {
          usageException('"${values[i]}" is not one of ${allowed.join(', ')}.');
        }
      }
    }
    return execute();
  }

  Future<int> execute();
}

/// A command that only groups others, such as `record`.
class LogspyBranch extends Command<int> {
  LogspyBranch(
    this.cli,
    this.name,
    this.description,
    List<LogspyCommand> subs,
  ) {
    subs.forEach(addSubcommand);
  }

  final Cli cli;

  @override
  final String name;

  @override
  final String description;

  @override
  void printUsage() => cli.io.out.writeln(usage);
}
