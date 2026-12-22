@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/platform/last_run_store_io.dart';

void main() {
  late Directory dir;
  late FileLastRunStore store;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('logspy-test');
    store = FileLastRunStore('my project/1', directory: dir);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('round trip and delete', () async {
    expect(await store.read('current'), isNull);
    await store.write('current', 'one');
    await store.write('current', 'two');
    expect(await store.read('current'), 'two');
    expect(dir.listSync(), hasLength(1));
    await store.delete('current');
    expect(dir.listSync(), isEmpty);
    expect(store.maxBytes, 1024 * 1024);
  });

  test('a crash mid-write leaves the last whole text', () async {
    await store.write('current', 'whole');
    final file = dir.listSync().single.path;
    File('$file.tmp').writeAsStringSync('half');
    expect(await store.read('current'), 'whole');
    await store.delete('current');
    expect(dir.listSync(), isEmpty);
  });

  test('bytes that are not UTF-8 are an error the keeper drops', () async {
    await store.write('current', 'x');
    File(dir.listSync().single.path).writeAsBytesSync([0xff, 0xfe, 0x00]);
    await expectLater(store.read('current'), throwsA(isA<FileSystemException>()));
  });
}
