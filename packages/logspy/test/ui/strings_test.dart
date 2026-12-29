// Reads the source, so it needs a file system.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Literals in lib/src/ui that are not text of the UI.
const _allowed = <String>{
  // The product's name, the default of LogSpyUi.title, and the default button.
  'LOGSPY', 'LS',
  // Fonts, a locale, file and data types.
  'monospace', 'Menlo', 'Consolas', 'Roboto Mono', 'Courier New', 'en', 'US',
  'data:image', 'text/plain', 'application/json', 'txt', 'har',
  // Keys, ids, placeholder names and words that come with the data.
  'logspy.button.v1', 'left', 'data', 'id', 'name', 'count', 'time', 'error', 'server', 'title',
  'status',
  'path', 'pop', 'remove', 'close', 'console', 'network', 'routes', 'errors', 'storage',
  'system', 'all', '{count}', '{code}', ' : runtime.config.timeZone.label}',
  r'LOGSPY: $logspyVersion',
  // In place of a method, for a WebSocket.
  'WS',
  // JSON literal rendered in the tree viewer.
  'null',
  // Methods, and what a request was made with.
  'POST', 'PUT', 'PATCH', 'io', 'dio', 'http', 'websocket',
  'HttpClient (dart:io)', 'Dio', 'package:http', 'WebSocket',
  // JSON field name read from GraphQL request bodies.
  'operationName', '"operationName"',
  // The note of an uploaded last run, for whoever opens it in the panel.
  'Logs from the last run, which ended with an error', 'Logs from the last run',
  // For developers: an assert, LOGSPY's own messages and error prefixes.
  'LogSpyScope missing', 'The button builder', 'The open shortcut',
  'Exception: ', 'Bad state: ', 'Invalid argument(s): ', 'Invalid argument: ',
  'TimeoutException: ',
};

// The text files LOGSPY writes are for developers and stay English.
const _exportFile = <String>{
  'LOGSPY export',
  '(nothing)',
  'Console',
  'Network',
  'Routes',
  'Errors',
  'Storage',
  'System',
  'LOGSPY messages',
  '# Bug Report',
  '_None_',
  'failed',
  'App',
  'Device',
  'Model',
  'OS',
  'Brand',
  r'- **LOGSPY:** $logspyVersion',
  r'- **App:** $summary',
  r'- **Device:** $summary',
};

void main() {
  test('no text of the UI is written outside strings.dart', () {
    final found = <String>[];
    final literal = RegExp(
      r''''((?:[^'\\\n]|\\.)*)'|"((?:[^"\\\n]|\\.)*)"''',
    );
    final interpolation = RegExp(r'\$\{[^{}]*(\{[^{}]*\})?[^{}]*\}|\$\w+');
    for (final file in Directory('lib/src/ui').listSync().whereType<File>()) {
      final name = file.uri.pathSegments.last;
      if (name == 'strings.dart' || name.endsWith('.g.dart')) continue;
      for (final line in file.readAsLinesSync()) {
        final code = line.trimLeft();
        if (code.startsWith('//') || code.startsWith('import ') || code.startsWith('export ')) {
          continue;
        }
        for (final match in literal.allMatches(line)) {
          final text = (match[1] ?? match[2])!;
          if (!RegExp('[A-Za-z]{2}').hasMatch(text.replaceAll(interpolation, ''))) continue;
          if (_allowed.contains(text) ||
              text.startsWith('logspy-') ||
              text.startsWith('data:image/')) {
            continue;
          }
          if (name == 'export.dart' && _exportFile.contains(text)) continue;
          // Messages that are only values put together, or go to diagnostics.
          final words = text.replaceAll(interpolation, '');
          if (text.startsWith(r'$') || text.startsWith(r'[$')) continue;
          if (name == 'export.dart' && text.contains(r'${')) continue;
          if (words.startsWith('Menu item "') || words.startsWith('Tab "')) continue;
          found.add('$name: $text');
        }
      }
    }
    expect(found, isEmpty, reason: 'move these to LogSpyStrings');
  });

  for (final (language, code) in [('Persian', 'fa'), ('Spanish', 'es'), ('Hindi', 'hi')]) {
    test('the $language example translates every text', () {
      final example = File('../../example/lib/looks/strings_$code.dart');
      if (!example.existsSync()) return; // The package on its own.
      final names = RegExp(r'^  final String (\w+);', multiLine: true)
          .allMatches(File('lib/src/ui/strings.dart').readAsStringSync())
          .map((m) => m[1]!);
      final translated = example.readAsStringSync();
      expect(names, isNotEmpty);
      expect(names.where((n) => !translated.contains('\n  $n:')), isEmpty);
    });
  }
}
