@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/capture/system.dart';
import 'package:logspy/src/platform/device_facts_web.dart';

void main() {
  test('reads the browser without a plugin', () async {
    final device = await readDeviceFacts();
    expect(device.os, isNull, reason: 'platform.dart already knows the OS on the web');
    expect(device.facts['User agent'], contains('Mozilla/5.0'));
    expect(device.facts['Browser'], 'chrome');
  });

  test('names browsers that also call themselves Chrome or Safari', () {
    const chrome = 'AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0 Safari/537.36';
    expect(browserNameOf(chrome), 'chrome');
    expect(browserNameOf('$chrome Edg/140.0'), 'edge');
    expect(browserNameOf('$chrome OPR/120.0'), 'opera');
    expect(
        browserNameOf('SamsungBrowser/28.0 Chrome/130.0 Mobile Safari/537.36'), 'samsungInternet');
    expect(browserNameOf('AppleWebKit/605.1.15 Version/18.0 Safari/604.1'), 'safari');
    expect(browserNameOf('Gecko/20100101 Firefox/140.0'), 'firefox');
    expect(browserNameOf('curl/8'), 'unknown');
  });

  test('a page without version.json still gives a snapshot', () async {
    final system = await SystemSnapshot.collect();
    expect(system.sections['App'], isNull);
    expect(system.sections['Device'], isNotEmpty);
    expect(system.os, isNot('unknown'));
  });
}
