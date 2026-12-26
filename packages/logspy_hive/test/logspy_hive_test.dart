import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:logspy_hive/logspy_hive.dart';

void main() {
  test('reads open Hive box entries up to maxEntries', () async {
    final dir = await Directory.systemTemp.createTemp('logspy_hive_test');
    addTearDown(() => dir.delete(recursive: true));
    Hive.init(dir.path);
    final box = await Hive.openBox<dynamic>('settings');
    addTearDown(box.close);

    await box.put('theme', 'dark');
    await box.put('lang', 'en');
    await box.put('extra', 'ignored');

    final provider = LogSpyHiveStorageProvider(box: box, maxEntries: 2);
    final values = await provider.read();
    expect(values, hasLength(2));
    expect(provider.id, 'hive:settings');
    expect(provider.label, 'Hive (settings)');
  });
}
