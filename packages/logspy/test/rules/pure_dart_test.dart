@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the rules are pure Dart, so the server Lab can compile them', () {
    final files = Directory('lib/src/rules').listSync().whereType<File>().toList();
    expect(files, isNotEmpty);
    final directive = RegExp(r'''^(?:import|export)\s+['"]([^'"]+)['"]''', multiLine: true);
    for (final file in files) {
      for (final match in directive.allMatches(file.readAsStringSync())) {
        final target = match[1]!;
        final allowed = const {'dart:collection', 'dart:convert', 'dart:math', 'dart:typed_data'}
                .contains(target) ||
            target == 'package:meta/meta.dart' ||
            !target.contains('/') && !target.contains(':');
        expect(allowed, isTrue, reason: '${file.path} imports $target');
      }
    }
  });
}
