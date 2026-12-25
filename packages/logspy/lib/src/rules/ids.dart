import 'dart:math';

final Random _random = _createRandom();
const String _chars = '0123456789abcdefghijklmnopqrstuvwxyz';

Random _createRandom() {
  try {
    return Random.secure();
  } catch (_) {
    return Random();
  }
}

/// A short random base-36 id, like the JS SDK's `getRandomId`.
String randomId([int length = 11]) {
  final buffer = StringBuffer();
  for (var i = 0; i < length; i++) {
    buffer.write(_chars[_random.nextInt(_chars.length)]);
  }
  return buffer.toString();
}
