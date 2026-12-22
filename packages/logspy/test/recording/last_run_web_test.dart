// The web store; runs on the VM and in Chrome.
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/platform/last_run_store_web.dart';
import 'package:logspy/src/recording/last_run.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(LogSpyRuntime.reset);

  test('local storage keeps at most 256 KB under logspy keys', () async {
    final runtime = LogSpyRuntime.forTest(
      const LogSpyConfig(enabled: true, server: 'srv:1', keepLastRun: true),
    );
    final store = PrefsLastRunStore('p');
    expect(store.maxBytes, 256 * 1024);
    final first = LastRunKeeper(runtime, store);
    await first.start();
    for (var i = 0; i < 400; i++) {
      first.add('console', i, '{"t":"${'x' * 2000}"}');
    }
    await first.flush();
    first.dispose();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), {'logspy.run.p.current'});
    expect(prefs.getString('logspy.run.p.current')!.length, lessThanOrEqualTo(256 * 1024));

    final second = LastRunKeeper(runtime, store);
    await second.start();
    expect(second.lastRun!.itemCount, greaterThan(100));
    expect(prefs.getKeys(), {'logspy.run.p.last'});
    await second.discard();
    expect(prefs.getKeys(), isEmpty);
    second.dispose();
  });

  test('a value of another type is dropped', () async {
    SharedPreferences.setMockInitialValues({'logspy.run.p.last': 5});
    final runtime = LogSpyRuntime.forTest(const LogSpyConfig(enabled: true, server: 'srv:1'));
    final keeper = LastRunKeeper(runtime, PrefsLastRunStore('p'));
    await keeper.start();
    expect(keeper.lastRun, isNull);
    expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
    keeper.dispose();
  });
}
