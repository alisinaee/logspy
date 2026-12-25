import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/capture/network/body_limit.dart';

LogSpyRemoteSettings _settings(Map<String, Object?> settings) => LogSpyRemoteSettings.parse({
      'success': true,
      'data': {'version': 1, 'settings': settings},
    })!;

void main() {
  const off = LogSpyCapture(
    print: false,
    debugPrint: false,
    errors: false,
    network: false,
    ioHttpClient: false,
    routes: false,
    storage: false,
  );
  const all = {
    'print': true,
    'debugPrint': true,
    'errors': true,
    'network': true,
    'ioHttpClient': true,
    'routes': true,
    'storage': true,
  };

  test('the panel cannot open a capture switch the app closed', () {
    final merged = _settings({'capture': all}).applyToCapture(off);
    expect([
      merged.print,
      merged.debugPrint,
      merged.errors,
      merged.network,
      merged.ioHttpClient,
      merged.routes,
      merged.storage,
    ], everyElement(isFalse));
  });

  test('every matching URL limit counts once the server has one, and the lowest wins', () {
    const own = LogSpyCapture(urlLimits: {'/api': 1024 * 1024});
    final merged = _settings({
      'privacy': {
        'urlLimits': {'/api/upload': 0},
      },
    }).applyToCapture(own);
    expect(LogSpyBodyLimit(merged, 'https://x.test/api/upload').max, 0);
    expect(LogSpyBodyLimit(merged, 'https://x.test/api/users').max, 1024 * 1024);
  });

  test('two server limits and a higher app limit give the lowest', () {
    const own = LogSpyCapture(maxBodyBytes: 1000, urlLimits: {'/export/big': 9000});
    final merged = _settings({
      'privacy': {
        'urlLimits': {'/export': 5000, '/export/big': 3000},
      },
    }).applyToCapture(own);
    expect(LogSpyBodyLimit(merged, '/export/big').max, 1000);
    expect(LogSpyBodyLimit(merged, '/export/small').max, 1000);
  });

  test('a server limit for other URLs leaves an app limit above maxBodyBytes', () {
    const own = LogSpyCapture(maxBodyBytes: 1000, urlLimits: {'/export': 5000});
    final merged = _settings({
      'privacy': {
        'urlLimits': {'/upload': 0},
      },
    }).applyToCapture(own);
    expect(LogSpyBodyLimit(merged, '/export').max, 5000);
  });

  test('an app config alone keeps the first match', () {
    const own = LogSpyCapture(urlLimits: {'/api': 1000, '/api/upload': 0});
    final merged = _settings({
      'capture': {'print': false},
    }).applyToCapture(own);
    expect(LogSpyBodyLimit(merged, '/api/upload').max, 1000);
  });
}
