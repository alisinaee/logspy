import 'package:logspy_mcp/src/api.dart';
import 'package:logspy_mcp/src/server.dart';
import 'package:logspy_mcp/src/session.dart';
import 'package:logspy_mcp/src/tools.dart';
import 'package:test/test.dart';

import 'control_test.dart' show Rpc;
import 'fake_server.dart';

const _id = 'a1b2c3d4e5f60718';

void main() {
  late FakeServer fake;
  late LogspyApi api;
  late SessionManager sessions;
  late LogspyTools tools;

  setUp(() async {
    fake = await FakeServer.start(password: 'secret-pw');
    api = LogspyApi(server: fake.server, password: 'secret-pw');
    sessions = SessionManager(api);
    tools = LogspyTools(api, sessions);
  });

  tearDown(() async {
    await sessions.dispose();
    api.close();
    await fake.stop();
  });

  test('set_issue_status needs control', () async {
    Future<Map<String, Object?>> listed({bool control = false}) async {
      final rpc = Rpc(tools, allowControl: control);
      await rpc.init();
      return rpc.tools();
    }

    final readOnly = await listed();
    expect(readOnly.keys, containsAll(['list_issues', 'get_issue']));
    expect(readOnly.keys, isNot(contains('set_issue_status')));
    final control = await listed(control: true);
    expect(control.keys, contains('set_issue_status'));
  });

  test('list and get mark app text as data', () async {
    final list = await tools.listIssues({'search': 'cart'});
    expect(fake.issueQuery, {
      'status': 'open',
      'range': '7d',
      'q': 'cart',
      'limit': '50',
    });
    final opening = list.indexOf('<device-data-');
    expect(opening, greaterThan(0));
    expect(list.indexOf('cart is empty'), greaterThan(opening));
    expect(list, contains('open (came back)'));

    final one = await tools.getIssue({'id': _id});
    expect(one, startsWith('<device-data-'));
    expect(
      one.indexOf('CartPage.pay (package:shop'),
      lessThan(one.indexOf('List.first')),
    );
    expect(one, contains('2 framework frame(s)'));
    expect(one, contains('-2.0s route info: push /checkout'));
  });

  test('set_issue_status changes them', () async {
    final out = await tools.setIssueStatus({
      'ids': [_id],
      'status': 'resolved',
    });
    expect(out, contains('Changed 1 of 1'));
    expect(fake.issues.single['status'], 'resolved');
  });

  test('unknown id and an old server are said plainly', () async {
    await expectLater(
      tools.getIssue({'id': 'ffff'}),
      throwsA(isA<LogspyNotFoundException>()),
    );
    fake.old12();
    final res = await runTool(tools.listIssues, {});
    expect(res.isError, isTrue);
    expect('${res.content.single}', contains('newer than 1.2.0'));
  });

  test('update_settings on an old server leaves reports out', () async {
    fake.old12();
    expect(
      await tools.updateSettings({
        'overrides': {'capture.print': false},
      }),
      contains('Saved global'),
    );
    expect(fake.settingsData, isNot(contains('reports')));
    await expectLater(
      tools.updateSettings({
        'overrides': {'reports.errors': true},
      }),
      throwsA(isA<LogspyException>()),
    );
    expect(fake.settingsVersion, 1);
  });
}
