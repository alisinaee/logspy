import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/protocol/atoms.dart';

enum _Color { red, green }

class _Point {
  _Point(this.x, this.y);
  final int x;
  final int y;
  Map<String, Object?> toJson() => {'x': x, 'y': y};
}

class _BadToString {
  @override
  String toString() => throw StateError('nope');
}

class _Plain {
  @override
  String toString() => 'plain-thing';
}

class _ThrowingJson {
  Object? toJson() => throw StateError('no json');
}

class _Failure extends Error {
  @override
  String toString() => 'failure!';
}

void main() {
  late AtomEncoder encoder;
  setUp(() => encoder = AtomEncoder());

  group('primitives', () {
    test('null, bool, int, double, string', () {
      expect(encoder.encode(null)['type'], 'null');
      expect(encoder.encode(null)['value'], isNull);
      expect(encoder.encode(true), containsPair('type', 'boolean'));
      expect(encoder.encode(true), containsPair('value', true));
      expect(encoder.encode(7), allOf(containsPair('type', 'number'), containsPair('value', 7)));
      expect(encoder.encode(1.5), containsPair('value', 1.5));
      expect(
          encoder.encode('hi'), allOf(containsPair('type', 'string'), containsPair('value', 'hi')));
    });

    test('every atom carries an id and primitives are not expandable', () {
      final atom = encoder.encode('x');
      expect(atom['id'], isA<String>());
      expect((atom['id']! as String).length, 11);
      expect(atom.containsKey('__atomId'), isFalse);
      expect(encoder.encode('x')['id'], isNot(atom['id']));
    });

    test('NaN and infinity become strings of type number', () {
      final nan = encoder.encode(double.nan);
      expect(nan['type'], 'number');
      expect(nan['value'], 'NaN');
      expect(encoder.encode(double.infinity)['value'], 'Infinity');
      expect(encoder.encode(double.negativeInfinity)['value'], '-Infinity');
    });

    test('BigInt gets an n suffix', () {
      final atom = encoder.encode(BigInt.parse('123456789012345678901234567890'));
      expect(atom['type'], 'bigint');
      expect(atom['value'], '123456789012345678901234567890n');
    });

    test('enums are strings', () {
      final atom = encoder.encode(_Color.green);
      expect(atom['type'], 'string');
      expect(atom['value'], '_Color.green');
      expect(encoder.encode(_Color.red)['value'], '_Color.red');
    });

    test('StackTrace is a string', () {
      final trace = StackTrace.fromString('#0 main (file.dart:1)');
      expect(encoder.encode(trace), containsPair('value', '#0 main (file.dart:1)'));
    });

    test('plain objects use toString', () {
      final atom = encoder.encode(_Plain());
      expect(atom['type'], 'string');
      expect(atom['value'], 'plain-thing');
    });
  });

  group('errors', () {
    test('an Exception becomes an error atom', () {
      final atom = encoder.encode(const FormatException('bad'));
      expect(atom['type'], 'error');
      expect(atom['value'], contains('bad'));
    });

    test('an Error with a stack includes the stack', () {
      Object? thrown;
      try {
        throw _Failure();
      } catch (e) {
        thrown = e;
      }
      final atom = encoder.encode(thrown);
      expect(atom['type'], 'error');
      final text = atom['value']! as String;
      expect(text, startsWith('failure!\n'));
      expect(text, contains('atoms_test.dart'));
    });

    test('an Error never thrown has no stack and no trailing newline', () {
      final atom = encoder.encode(_Failure());
      expect(atom['value'], 'failure!');
    });
  });

  group('expandable values', () {
    test('a map becomes an atom with id and preview', () {
      final atom = encoder.encode({'a': 1, 'b': 'x'});
      expect(atom['type'], 'atom');
      expect(atom['__atomId'], atom['id']);
      expect(atom['value'], '{a: 1, b: "x"}');
    });

    test('a list preview shows the length', () {
      final atom = encoder.encode([1, 2, 3]);
      expect(atom['type'], 'atom');
      expect(atom['value'], '(3) [1, 2, 3]');
    });

    test('long lists and maps are clipped in the preview', () {
      expect(AtomEncoder.preview(List.generate(20, (i) => i)), contains('…'));
      expect(AtomEncoder.preview({for (var i = 0; i < 9; i++) 'k$i': i}), contains(', …}'));
      expect(AtomEncoder.preview({'a': 'x' * 500}).length, lessThanOrEqualTo(80));
    });

    test('nested values show short placeholders in the preview', () {
      expect(
          AtomEncoder.preview({
            'm': {'a': 1},
            'l': [1]
          }),
          '{m: {…}, l: […]}');
      expect(AtomEncoder.preview({'s': 'y' * 40}), contains('…'));
    });

    test('a non-list iterable previews with its type', () {
      final atom = encoder.encode({1, 2});
      expect(atom['type'], 'atom');
      expect(atom['value'], contains('{1, 2}'));
    });

    test('an object with toJson becomes an atom', () {
      final atom = encoder.encode(_Point(1, 2));
      expect(atom['type'], 'atom');
      expect(atom['__atomId'], atom['id']);
      expect(atom['value'], '_Point {…}');
    });

    test('detail of a map returns one atom per entry', () {
      final atom = encoder.encode({'a': 1, 'b': 'two', 'c': null});
      final detail = encoder.detail(atom['__atomId']! as String);
      expect(detail.keys, ['a', 'b', 'c']);
      expect((detail['a']! as Map)['value'], 1);
      expect((detail['b']! as Map)['value'], 'two');
      expect((detail['c']! as Map)['type'], 'null');
    });

    test('detail of a list uses indexes and a length', () {
      final atom = encoder.encode(['x', 'y']);
      final detail = encoder.detail(atom['__atomId']! as String);
      expect(detail.keys, ['0', '1', 'length']);
      expect((detail['length']! as Map)['value'], 2);
    });

    test('detail of a lazy iterable counts the items', () {
      final atom = encoder.encode([1, 2, 3].map((e) => e * 2));
      final detail = encoder.detail(atom['__atomId']! as String);
      expect((detail['length']! as Map)['value'], 3);
      expect((detail['2']! as Map)['value'], 6);
    });

    test('detail of a toJson object lists json fields and runtimeType', () {
      final atom = encoder.encode(_Point(3, 4));
      final detail = encoder.detail(atom['__atomId']! as String);
      expect((detail['x']! as Map)['value'], 3);
      expect((detail['y']! as Map)['value'], 4);
      expect((detail['runtimeType']! as Map)['value'], '_Point');
    });

    test('detail when toJson throws falls back to toString', () {
      final atom = encoder.encode(_ThrowingJson());
      expect(atom['type'], 'atom');
      final detail = encoder.detail(atom['__atomId']! as String);
      expect((detail['value']! as Map)['value'], "Instance of '_ThrowingJson'");
    });

    test('nested maps and lists are atoms with their own ids', () {
      final atom = encoder.encode({
        'inner': {
          'deep': [1, 2]
        },
      });
      final outer = encoder.detail(atom['__atomId']! as String);
      final inner = outer['inner']! as Map<String, Object?>;
      expect(inner['type'], 'atom');
      final innerDetail = encoder.detail(inner['__atomId']! as String);
      final deep = innerDetail['deep']! as Map<String, Object?>;
      expect(deep['type'], 'atom');
      final deepDetail = encoder.detail(deep['__atomId']! as String);
      expect((deepDetail['1']! as Map)['value'], 2);
    });

    test('non-string map keys are stringified', () {
      final atom = encoder.encode({1: 'a', #sym: 'b'});
      final detail = encoder.detail(atom['__atomId']! as String);
      expect(detail.keys, containsAll(['1', 'Symbol("sym")']));
    });

    test('maps over 500 entries are truncated with a summary', () {
      final atom = encoder.encode({for (var i = 0; i < 520; i++) 'k$i': i});
      final detail = encoder.detail(atom['__atomId']! as String);
      expect(detail.length, 501);
      expect(detail.containsKey('…'), isTrue);
      expect((detail['…']! as Map)['value'], '20 more');
    });

    test('lists over 500 items are truncated', () {
      final atom = encoder.encode(List.generate(600, (i) => i));
      final detail = encoder.detail(atom['__atomId']! as String);
      expect(detail.containsKey('500'), isFalse);
      expect(detail.containsKey('…'), isTrue);
      expect((detail['length']! as Map)['value'], 600);
    });
  });

  group('capacity and unknown ids', () {
    test('an unknown id gives an empty answer', () {
      expect(encoder.detail('does-not-exist'), isEmpty);
      expect(encoder.detail(''), isEmpty);
    });

    test('the oldest expandable values are evicted first', () {
      final small = AtomEncoder(capacity: 3);
      final ids = [
        for (var i = 0; i < 5; i++) small.encode({'n': i})['__atomId']! as String,
      ];
      expect(small.detail(ids[0]), isEmpty);
      expect(small.detail(ids[1]), isEmpty);
      for (final id in ids.skip(2)) {
        expect(small.detail(id), isNotEmpty);
      }
    });

    test('primitives never use capacity', () {
      final small = AtomEncoder(capacity: 1);
      final keep = small.encode([1])['__atomId']! as String;
      for (var i = 0; i < 10; i++) {
        small.encode('s$i');
        small.encode(i);
      }
      expect(small.detail(keep), isNotEmpty);
    });
  });

  group('safeToString', () {
    test('returns toString normally', () {
      expect(safeToString(12), '12');
      expect(safeToString(null), 'null');
    });

    test('falls back to the runtime type when toString throws', () {
      expect(safeToString(_BadToString()), '<_BadToString>');
    });

    test('encode survives a value whose toString throws', () {
      final atom = encoder.encode(_BadToString());
      expect(atom['type'], 'string');
      expect(atom['value'], '<_BadToString>');
    });

    test('an exception whose toString throws still encodes', () {
      final atom = encoder.encode(_BadException());
      expect(atom['type'], 'error');
      expect(atom['value'], '<_BadException>');
    });

    test(
      'a map key whose toString throws does not break encode or detail',
      () {
        final atom = encoder.encode({_BadToString(): 1});
        final detail = encoder.detail(atom['__atomId']! as String);
        expect(detail.keys, ['<_BadToString>']);
      },
    );

    test('preview of an object whose toString throws does not throw', () {
      expect(AtomEncoder.preview(_BadToString()), '_BadToString {…}');
    });
  });
}

class _BadException implements Exception {
  @override
  String toString() => throw StateError('bad');
}
