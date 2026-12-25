import 'dart:convert';

import 'package:dart_mcp/server.dart';
import 'package:logspy_mcp/client.dart';
import 'package:logspy_mcp/src/api.dart';
import 'package:logspy_mcp/src/server.dart';
import 'package:logspy_mcp/src/session.dart';
import 'package:logspy_mcp/src/tools.dart';
import 'package:test/test.dart';

import 'control_test.dart' show Rpc, addr;
import 'fake_server.dart';

void main() {
  group('settings API and client', () {
    late FakeServer fake;
    late LogspyClient client;

    setUp(() async {
      fake = await FakeServer.start(password: 'secret-pw');
      client = LogspyClient(server: fake.server, password: 'secret-pw');
    });

    tearDown(() async {
      await client.close();
      await fake.stop();
    });

    test('settingsUrl and labUrl point to hash routes', () {
      expect(
        client.settingsUrl().toString(),
        'http://127.0.0.1:${fake.port}/#/settings',
      );
      expect(client.labUrl().toString(), 'http://127.0.0.1:${fake.port}/#/lab');
    });

    test(
      'GET /settings needs no login for one project and merges it',
      () async {
        final unauth = LogspyClient(server: fake.server);
        addTearDown(unauth.close);
        await expectLater(unauth.settings(), throwsA(isA<LogspyException>()));
        final initial = await client.settings();
        expect(initial['version'], 0);
        expect(initial['editable'], isTrue);
        expect(initial['historyCount'], 0);

        final global = defaultSettingsMap();
        applySettingPath(global, 'privacy.headers', ['x-global']);
        applySettingPath(global, 'privacy.maxBodyBytes', 100000);
        final shopOverride = defaultSettingsMap();
        applySettingPath(shopOverride, 'privacy.headers', ['x-shop']);
        applySettingPath(
          shopOverride,
          'privacy.maxBodyBytes',
          200000,
        ); // weaker
        final saved = await client.saveSettings(
          version: 0,
          settings: global,
          projects: {'shop': shopOverride},
          note: 'Initial policy',
        );
        expect(saved['version'], 1);
        expect(saved['note'], 'Initial policy');

        final merged = await unauth.settings(project: 'shop');
        final ms = (merged['settings'] as Map).cast<String, Object?>();
        expect(getSettingPath(ms, 'privacy.headers'), ['x-global', 'x-shop']);
        expect(getSettingPath(ms, 'privacy.maxBodyBytes'), 100000);
        // A project's view holds its version and settings only.
        expect(merged.keys, unorderedEquals(['version', 'settings']));
      },
    );

    test('saveSettings handles 409 conflict, history, and rollback', () async {
      final v1Settings = defaultSettingsMap();
      applySettingPath(v1Settings, 'capture.print', false);
      final v1 = await client.saveSettings(
        version: 0,
        settings: v1Settings,
        note: 'turn off print',
      );
      expect(v1['version'], 1);

      final v2Settings = deepCopySettings(v1Settings);
      applySettingPath(v2Settings, 'privacy.keys', ['iban']);
      final v2 = await client.saveSettings(
        version: 1,
        settings: v2Settings,
        note: 'hide iban',
      );
      expect(v2['version'], 2);

      // Stale version fails with 409 message preserved.
      await expectLater(
        client.saveSettings(version: 0, settings: v2Settings),
        throwsA(
          isA<LogspyException>().having(
            (e) => e.message,
            'message',
            allOf(contains('HTTP 409'), contains('VERSION_CONFLICT')),
          ),
        ),
      );

      final history = await client.settingsHistory();
      expect(history, hasLength(1));
      expect(history.single['version'], 1);

      // Rollback missing target fails with 404 message.
      await expectLater(
        client.rollbackSettings(version: 2, targetVersion: 99),
        throwsA(
          isA<LogspyException>().having(
            (e) => e.message,
            'message',
            allOf(contains('HTTP 404'), contains('VERSION_NOT_FOUND')),
          ),
        ),
      );

      final rolled = await client.rollbackSettings(
        version: 2,
        targetVersion: 1,
        note: 'revert iban',
      );
      expect(rolled['version'], 3);
      expect(rolled['note'], 'revert iban');
      final rs = (rolled['settings'] as Map).cast<String, Object?>();
      expect(getSettingPath(rs, 'capture.print'), isFalse);
      expect(getSettingPath(rs, 'privacy.keys'), isEmpty);
    });

    test('pushSettings sends /settings reload', () async {
      final reply = await client.pushSettings(addr);
      expect(reply.ok, isTrue);
      expect(reply.text, 'Settings reloaded.');
      expect(fake.commands, contains('/settings reload'));
    });

    test(
      'write fails with 403 PASSWORD_REQUIRED when no password set',
      () async {
        final open = await FakeServer.start();
        final openClient = LogspyClient(server: open.server);
        addTearDown(() async {
          await openClient.close();
          await open.stop();
        });
        await expectLater(
          openClient.saveSettings(version: 0, settings: defaultSettingsMap()),
          throwsA(
            isA<LogspyException>().having(
              (e) => e.message,
              'message',
              allOf(
                contains('HTTP 403'),
                contains('PASSWORD_REQUIRED'),
                contains('Set a panel password'),
              ),
            ),
          ),
        );
      },
    );
  });

  group('settings and lab MCP tools', () {
    late FakeServer fake;
    late LogspyApi api;
    late SessionManager sessions;
    late LogspyTools tools;

    setUp(() async {
      fake = await FakeServer.start(password: 'pw');
      api = LogspyApi(server: fake.server, password: 'pw');
      sessions = SessionManager(api);
      tools = LogspyTools(api, sessions);
    });

    tearDown(() async {
      await sessions.dispose();
      api.close();
      await fake.stop();
    });

    test(
      'read_settings and simulate_settings are registered read-only',
      () async {
        final rpc = Rpc(tools);
        addTearDown(rpc.server.shutdown);
        await rpc.init();
        final listed = await rpc.tools();
        for (final name in ['read_settings', 'simulate_settings']) {
          expect(listed.keys, contains(name));
          expect(
            ((listed[name] as Map)['annotations'] as Map)['readOnlyHint'],
            isTrue,
          );
        }
        expect(listed.keys, isNot(contains('update_settings')));
        expect(listed.keys, isNot(contains('push_settings')));
      },
    );

    test('update_settings, read_settings, push_settings flow', () async {
      final rpc = Rpc(tools, allowControl: true);
      addTearDown(rpc.server.shutdown);
      final init = await rpc.init();
      expect(init['instructions'], contains('update_settings'));
      expect(init['instructions'], contains('push_settings'));

      final before = await tools.readSettings({});
      expect(before, contains('version: 0'));
      expect(before, contains('All settings are at app defaults.'));

      final updated = await tools.updateSettings({
        'overrides': {
          'privacy.keys': ['iban'],
          'capture': {'print': false},
        },
        'note': 'tighten privacy',
      });
      expect(updated, contains('v0 -> v1'));
      expect(updated, contains('privacy.keys'));
      expect(updated, contains('capture.print'));

      final projectUpdated = await tools.updateSettings({
        'project': 'shop',
        'overrides': {
          'privacy.headers': ['x-shop-secret'],
        },
      });
      expect(projectUpdated, contains('project:shop'));

      final afterGlobal = await tools.readSettings({});
      expect(afterGlobal, contains('privacy.keys: iban'));
      expect(afterGlobal, contains('Project overrides: shop'));

      final afterProject = await tools.readSettings({'project': 'shop'});
      expect(afterProject, contains('scope: project:shop'));
      expect(afterProject, contains('privacy.headers: x-shop-secret'));
      expect(afterProject, contains('privacy.keys: iban'));

      final pushed = await tools.pushSettings({'address': addr});
      expect(pushed, contains('Settings reloaded.'));
      expect(fake.commands, contains('/settings reload'));
    });

    test(
      'simulate_settings supports scenarios, custom samples and server compare',
      () async {
        final all = await tools.simulateSettings({});
        for (final s in labScenarios) {
          expect(all, contains('${s.id}: '));
        }

        final single = await tools.simulateSettings({
          'scenario': 'payment-pii',
          'draft': {
            'privacy.keys': ['iban'],
            'privacy.patterns': ['phone', 'iran_national_id'],
          },
        });
        expect(single, contains('visible: Merchant key header'));
        expect(single, contains('published instead:'));

        await tools.updateSettings({
          'overrides': {
            'privacy.keys': ['tenant_key'],
          },
        });
        final custom = await tools.simulateSettings({
          'url': 'https://api.example.com/pay?tenant_key=abc123',
          'body': '{"tenant_key":"xyz987","note":"hello"}',
          'headers': {'X-Internal': 'val123'},
          'overrides': {
            'privacy.headers': ['x-internal'],
          },
          'secrets': ['abc123', 'xyz987', 'val123'],
          'compare_with_server': true,
        });
        expect(custom, contains('server settings v1'));
        expect(custom, contains('hidden: Your value 1, Your value 2'));
        expect(custom, contains('<redacted>'));
        expect(custom, contains('published instead:'));

        final bad = await runTool(tools.simulateSettings, {
          'scenario': 'login-auth',
          'text': 'conflict',
        });
        expect(bad.isError, isTrue);
        expect(
          jsonEncode((bad.content.single as TextContent).text),
          contains('not both'),
        );
      },
    );

    test('try_settings is a control tool and sends only what is set', () async {
      final read = Rpc(tools);
      addTearDown(read.server.shutdown);
      await read.init();
      expect((await read.tools()).keys, isNot(contains('try_settings')));

      final tried = await tools.trySettings({
        'address': addr,
        'overrides': {
          'privacy.keys': ['iban'],
          'capture': {'print': false, 'routes': null},
        },
      });
      expect(tried, contains('Trying the draft'));
      expect(
        fake.commands.last,
        '/settings try {"privacy":{"keys":["iban"]},'
        '"capture":{"print":false}}',
      );
      await tools.trySettings({'address': addr, 'stop': true});
      expect(fake.commands.last, '/settings try off');
    });

    test('writes keep what this version does not know', () async {
      fake.settingsData['privacy'] = {
        ...fake.settingsData['privacy']! as Map,
        'newer': 7,
      };
      fake.settingsProjects = {
        'shop': {
          'theme': {'newer': 'x'},
        },
      };
      await tools.updateSettings({
        'overrides': {'capture.print': false},
      });
      await tools.updateSettings({
        'project': 'shop',
        'overrides': {'capture.print': false},
      });
      expect((fake.settingsData['privacy']! as Map)['newer'], 7);
      expect(
        ((fake.settingsProjects['shop']! as Map)['theme'] as Map)['newer'],
        'x',
      );
      expect((fake.settingsData['capture']! as Map)['print'], isFalse);
    });
  });

  group('settings helpers', () {
    test('parse, validate, apply, reset and diff round-trip', () {
      final s = defaultSettingsMap();
      applySettingPath(s, 'privacy.maxBodyBytes', '65536');
      expect(getSettingPath(s, 'privacy.maxBodyBytes'), 65536);
      applySettingPath(s, 'privacy.urlLimits', '{"/export":1024}');
      expect(getSettingPath(s, 'privacy.urlLimits'), {'/export': 1024});

      final after = deepCopySettings(s);
      resetSettingPath(after, 'privacy.maxBodyBytes');
      final diff = diffSettings(s, after);
      expect(diff, hasLength(1));
      expect(diff.single.key, 'privacy.maxBodyBytes');
      expect(diff.single.before, 65536);
      expect(diff.single.after, isNull);
    });
  });
}
