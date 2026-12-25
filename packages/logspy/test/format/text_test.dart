import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/format/text.dart';

void main() {
  test('stripAnsi removes colour codes', () {
    expect(stripAnsi('\x1b[31mred\x1b[0m plain \x1b[1;32mgreen\x1b[0m'), 'red plain green');
    expect(stripAnsi('no codes'), 'no codes');
    expect(stripAnsi('\x1b[2K\x1b[1Gline'), 'line');
  });

  group('isBoxSeparator', () {
    test('recognises borders', () {
      expect(isBoxSeparator('┌──────────'), isTrue);
      expect(isBoxSeparator('└────────┘'), isTrue);
      expect(isBoxSeparator('├──────┤'), isTrue);
      expect(isBoxSeparator('\x1b[33m┌────\x1b[0m'), isTrue);
    });

    test(
      'recognises the dotted divider that the logger package prints',
      () {
        expect(isBoxSeparator('├┄┄┄┄┄┄┄┄'), isTrue);
        expect(cleanPrinted('┌────\n│ a\n├┄┄┄┄\n│ b\n└────'), 'a\nb');
      },
    );

    test('rejects text, empty and plain dashes', () {
      expect(isBoxSeparator('│ hello │'), isFalse);
      expect(isBoxSeparator(''), isFalse);
      expect(isBoxSeparator('   '), isFalse);
      expect(isBoxSeparator('-----'), isFalse);
    });
  });

  group('stripBoxBorder', () {
    test('removes the side borders', () {
      expect(stripBoxBorder('│ hello world │'), 'hello world');
      expect(stripBoxBorder('  │ indented'), 'indented');
      expect(stripBoxBorder('text │'), 'text');
      expect(stripBoxBorder('\x1b[32m│ coloured\x1b[0m'), 'coloured');
    });

    test('keeps inner pipes', () {
      expect(stripBoxBorder('a │ b'), 'a │ b');
    });
  });

  group('cleanPrinted', () {
    test('returns plain text untouched', () {
      const text = '  keep my spacing\n\nand blank lines  ';
      expect(cleanPrinted(text), text);
    });

    test('cleans a boxed block', () {
      const block = '┌─────────────\n│ Title\n├─────────────\n│ body line\n└─────────────';
      expect(cleanPrinted(block), 'Title\nbody line');
    });

    test('removes colour codes and trims blank edges', () {
      expect(cleanPrinted('\n\n\x1b[31mred\x1b[0m\n\n'), 'red');
    });

    test('a block of only borders becomes empty', () {
      expect(cleanPrinted('┌────\n└────'), '');
    });
  });

  test('cutting never splits an emoji', () {
    expect(cutText('ab😀', 3), 'ab');
    expect(cutText('ab😀', 4), 'ab😀');
    expect(cutText('abc', 3), 'abc');
  });

  test('half an emoji becomes a mark, whole ones stay', () {
    final [high, low] = '😀'.split('');
    expect(wellFormed('a${high}b'), 'a�b');
    expect(wellFormed('a$high'), 'a�');
    expect(wellFormed('${low}b'), '�b');
    expect(wellFormed('$low$high'), '��');
    expect(wellFormed('$high😀'), '�😀');
    for (final text in ['', 'سلام', 'a😀b👩‍👩‍👧']) {
      expect(wellFormed(text), same(text));
    }
  });
}
