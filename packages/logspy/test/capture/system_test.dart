import 'dart:convert';
import 'dart:ui';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/capture/system.dart';
import 'package:logspy/src/core/runtime.dart';

import '../core/remote_harness.dart';

Map<Object?, Object?> _screen(Object? wire) =>
    (((wire! as Map)['system']! as Map)['details']! as Map)['Screen']! as Map;

void main() {
  late TestFlutterView view;

  setUp(() {
    view = TestWidgetsFlutterBinding.ensureInitialized().platformDispatcher.views.first;
    addTearDown(view.reset);
    addTearDown(LogSpyRuntime.reset);
    // As on Android, where the first size comes after the app has started.
    view
      ..physicalSize = Size.zero
      ..devicePixelRatio = 1;
  });

  void turnUpright() => view
    ..physicalSize = const Size(1080, 2400)
    ..devicePixelRatio = 2.5;

  test('without a size yet, none is told', () {
    final sections = SystemSnapshot.fallback().sections;
    expect(sections['Screen'], isNot(contains('Size')));
    expect(sections['Screen'], contains('Locale'));
  });

  test('the panel gets the screen as it is now', () {
    fakeAsync((async) {
      final remote = Remote()..connect();
      async.flushMicrotasks();
      remote.join();

      Map<Object?, Object?> ask() {
        remote.send('refresh', 'system');
        async.flushMicrotasks();
        final data = (remote.unicast.last['content']! as Map)['data']! as Map;
        expect(data['type'], 'system');
        return _screen(data['data']);
      }

      remote.runtime.system = SystemSnapshot.fallback();
      turnUpright();
      expect(ask(), containsPair('Size', '432 × 960 dp'));
      expect(ask(), containsPair('Pixel ratio', '2.50'));
      view.physicalSize = const Size(2400, 1080);
      expect(ask(), containsPair('Size', '960 × 432 dp'));
    });
  });

  test('so do recordings, which keep one copy', () {
    final runtime = Remote().runtime..system = SystemSnapshot.fallback();
    final added = <String>[];
    runtime.recorder.onItem = (type, _, json) => added.add(json);
    runtime.recordSystem();
    turnUpright();
    runtime.recordSystem();
    expect(runtime.recorder.length, 1);
    expect(_screen(jsonDecode(added.first)), isNot(contains('Size')));
    expect(_screen(jsonDecode(added.last)), containsPair('Size', '432 × 960 dp'));
  });
}
