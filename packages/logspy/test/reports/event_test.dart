import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/reports/event.dart';

class _CartFailure implements Exception {}

void main() {
  test('names the class of an error', () {
    expect(errorTypeOf(StateError('x')), 'StateError');
    expect(errorTypeOf(RangeError.index(3, [1])), 'RangeError');
    expect(errorTypeOf(ArgumentError('x')), 'ArgumentError');
    expect(errorTypeOf(UnimplementedError()), 'UnimplementedError');
    expect(errorTypeOf(UnsupportedError('x')), 'UnsupportedError');
    expect(errorTypeOf(const FormatException('x')), 'FormatException');
    expect(errorTypeOf(TimeoutException('x')), 'TimeoutException');
    expect(errorTypeOf(FlutterError('x')), 'FlutterError');
    expect(errorTypeOf(_CartFailure()), 'CartFailure');
  });

  test('has no name for something that is only a text', () {
    expect(errorTypeOf(null), isNull);
    expect(errorTypeOf('went wrong'), isNull);
    expect(errorTypeOf(4), isNull);
  });
}
