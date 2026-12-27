import 'dart:convert';
import 'dart:io';

import '../base.dart';

Uri _symbolsUri(Cli cli) {
  final target = cli.resolveServer();
  final server = target.server?.trim() ?? '';
  if (server.isEmpty) {
    throw StateError('Set --server or LOGSPY_SERVER first.');
  }
  final scheme = target.ssl || server.startsWith('https://') ? 'https' : 'http';
  final host = server
      .replaceFirst(RegExp(r'^https?://'), '')
      .replaceAll(RegExp(r'/+$'), '');
  return Uri.parse('$scheme://$host/api/v1/symbols');
}

Future<String> _readResponse(HttpClientResponse res) async {
  return utf8.decode(await res.fold<List<int>>([], (a, b) => a..addAll(b)));
}

class SymbolsListCommand extends LogspyCommand {
  SymbolsListCommand(super.cli) {
    addJson();
  }

  @override
  String get name => 'list';

  @override
  String get description => 'List uploaded symbol maps on the server.';

  @override
  Future<int> execute() async {
    final http = HttpClient();
    try {
      final req = await http.getUrl(_symbolsUri(cli));
      final res = await req.close();
      final body = await _readResponse(res);
      if (res.statusCode != 200) {
        cli.note('HTTP ${res.statusCode}: $body');
        return 1;
      }
      if (asJson) {
        cli.line(body);
        return 0;
      }
      final decoded = jsonDecode(body) as Map<String, dynamic>;
      final data = (decoded['data'] as Map<String, dynamic>?) ?? const {};
      final items = (data['symbols'] as List?) ?? const [];
      if (items.isEmpty) {
        cli.line('No symbol bundles uploaded.');
        return 0;
      }
      for (final raw in items.cast<Map<String, dynamic>>()) {
        cli.line(
          '${raw['project']} ${raw['version']} (${raw['platform']}) — ${raw['size']} bytes',
        );
      }
      return 0;
    } finally {
      http.close(force: true);
    }
  }
}

class SymbolsUploadCommand extends LogspyCommand {
  SymbolsUploadCommand(super.cli) {
    argParser
      ..addOption('project', mandatory: true, help: 'Project name.')
      ..addOption('version', mandatory: true, help: 'App version.')
      ..addOption(
        'platform',
        mandatory: true,
        help: 'Platform (web, android, ios, macos, linux, windows).',
      )
      ..addOption(
        'format',
        allowed: ['sourcemap', 'dart-symbols'],
        defaultsTo: 'sourcemap',
        help: 'Symbol file format.',
      );
  }

  @override
  String get name => 'upload';

  @override
  String get description => 'Upload a source map or Dart symbols JSON file.';

  @override
  List<Positional> get positionals => const [
    Positional('file', 'Path to the JSON source map or Dart symbols file.'),
  ];

  @override
  Future<int> execute() async {
    final file = File(values.first);
    if (!file.existsSync()) {
      cli.note('File not found: ${file.path}');
      return 2;
    }
    final raw = await file.readAsString();
    final payload = jsonEncode({
      'project': option('project'),
      'version': option('version'),
      'platform': option('platform'),
      'format': option('format'),
      'data': jsonDecode(raw),
    });
    final http = HttpClient();
    try {
      final req = await http.postUrl(_symbolsUri(cli));
      req.headers.contentType = ContentType.json;
      req.write(payload);
      final res = await req.close();
      final body = await _readResponse(res);
      if (res.statusCode != 200) {
        cli.note('HTTP ${res.statusCode}: $body');
        return 1;
      }
      cli.line(
        'Uploaded symbols for ${option('project')} ${option('version')} (${option('platform')}).',
      );
      return 0;
    } finally {
      http.close(force: true);
    }
  }
}
