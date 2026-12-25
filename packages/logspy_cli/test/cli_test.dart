import 'dart:convert';
import 'dart:io';

import 'package:logspy_cli/src/runner.dart';
import 'package:logspy_cli/src/schema.dart';
import 'package:logspy_cli/src/base.dart';
import 'package:logspy_cli/src/skills.g.dart';
import 'package:logspy_cli/src/version.dart';
import 'package:test/test.dart';

import '../tool/gen_skills.dart';
import 'harness.dart';

const addr = 'room-abc123';

Map<String, Object?> map(Object? v) => v! as Map<String, Object?>;
List<Object?> list(Object? v) => v! as List<Object?>;

void main() {
  late Harness h;
  setUp(() async => h = await Harness.start());
  tearDown(() => h.stop());

  Future<Result> ok(List<String> args) async {
    final r = await h.call(args);
    expect(r.code, 0, reason: '$args: ${r.err}');
    return r;
  }

  void addSecond() => h.fake.others.add({
    ...h.fake.room(),
    'address': 'room-abd999',
    'group': 'other',
    'tags': {'title': 'Cart', 'tracking': 'off', 'user': 'u_82'},
  });

  group('devices', () {
    test('table and JSON', () async {
      final human = await ok(['devices']);
      expect(human.out, contains('DEVICE'));
      expect(human.out, contains('Home page'));
      expect(human.out, contains('u_82'));
      final d = map(list((await ok(['devices', '--json'])).json).single);
      expect(d.keys, [
        'address',
        'project',
        'title',
        'name',
        'os',
        'sdk',
        'connected',
        'watched',
        'lastActive',
        'tracking',
        'remoteControl',
        'recordingSince',
        'user',
        'traits',
        'actions',
        'secret',
      ]);
      expect(d['tracking'], 'on');
      expect(d['actions'], ['Clear cache', 'Log out']);
    });

    test('filters', () async {
      addSecond();
      Future<List<Object?>> titles(List<String> f) async => [
        for (final d in list((await ok(['devices', '--json', ...f])).json))
          map(d)['title'],
      ];
      expect(await titles([]), ['Home page', 'Cart']);
      expect(await titles(['--project', 'other']), ['Cart']);
      expect(await titles(['--tracking', 'on']), ['Home page']);
      expect(await titles(['--user', 'nobody']), isEmpty);
      expect(await titles(['--recording']), isEmpty);
      expect((await h.call(['devices', '--tracking', 'maybe'])).code, 64);
      expect(
        (await ok(['devices', '--user', 'x'])).err,
        contains('No devices match'),
      );
    });

    test('watch prints changes, then stops on Ctrl+C', () async {
      final r = await h.follow(
        ['devices', '--watch', '--interval', '1', '--json'],
        during: () async {
          h.fake.tags['tracking'] = 'off';
          await Future<void>.delayed(const Duration(milliseconds: 1200));
          h.fake.others.clear();
        },
      );
      expect(r.code, 0);
      expect([for (final l in r.lines) map(l)['event']], ['joined', 'changed']);
    });
  });

  group('choosing a device', () {
    test('prefix, user id and title work', () async {
      for (final name in ['room-ab', 'u_82', 'home PAGE', '$addr#x']) {
        expect(
          map((await ok(['status', name, '--json'])).json)['address'],
          addr,
        );
      }
    });

    test('unknown is 2', () async {
      final r = await h.call(['logs', 'nope']);
      expect(r.code, 2);
      expect(r.err, contains('No device matches'));
      expect(r.out, isEmpty);
    });

    test('ambiguous is 2 and lists the candidates', () async {
      addSecond();
      final r = await h.call(['status', 'u_82']);
      expect(r.code, 2);
      expect(r.err, contains('matches 2 devices'));
      expect(r.err, contains(addr));
      expect(r.err, contains('room-abd999'));
    });
  });

  group('reading', () {
    test('logs with filters, human and JSON', () async {
      final r = await ok(['logs', addr]);
      expect(r.out, contains('LOG   hello 42'));
      expect(r.out, contains('[route] push page "Home" /home'));
      expect(r.out, contains('\n        at main (app.dart:1)'));
      final errors = list(
        (await ok(['logs', addr, '--level', 'error', '--json'])).json,
      );
      expect(map(errors.single)['level'], 'error');
      expect(
        (await ok(['logs', addr, '--search', 'HELLO', '--limit', '1'])).out,
        contains('hello'),
      );
      expect((await h.call(['logs', addr, '--limit', '0'])).code, 64);
      expect((await h.call(['logs', addr, '--level', 'loud'])).code, 64);
    });

    test('logs --follow prints history, then new lines as JSON', () async {
      final r = await h.follow(
        ['logs', addr, '--follow', '--json'],
        during:
            () async => h.fake.broadcast(
              FakeServer.consoleMsg('n', 'info', [FakeServer.atom('fresh')]),
            ),
      );
      expect(r.code, 0);
      expect(r.lines, hasLength(5));
      expect(map(r.lines.last)['text'], 'fresh');
    });

    test('a lost connection ends follow with 1', () async {
      final running = h.call(['logs', addr, '--follow']);
      await Future<void>.delayed(const Duration(milliseconds: 700));
      for (final s in h.fake.sockets) {
        await s.close();
      }
      final r = await running;
      expect(r.code, 1);
      expect(r.err, contains('Lost the connection'));
    });

    test('errors', () async {
      final r = await ok(['errors', addr]);
      expect(r.out, contains('TypeError: x is null'));
      expect(r.out, contains('route: /home'));
      expect(r.out, isNot(contains('hello')));
      expect(list((await ok(['errors', addr, '--json'])).json), hasLength(1));
      h.fake.history = [];
      expect((await ok(['errors', addr])).err, contains('No errors'));
    });

    test('network', () async {
      final r = await ok(['network', addr]);
      expect(r.out, contains('https://api.test/login'));
      final failed = list(
        (await ok(['network', addr, '--failed', '--json'])).json,
      );
      expect(map(failed.single), {
        'id': 'n1',
        'time': '2026-12-14T06:00:00.100Z',
        'type': null,
        'method': 'GET',
        'url': 'https://api.test/items?page=1',
        'status': 500,
        'durationMs': 250,
        'pending': false,
        'failed': true,
      });
      expect(
        (await ok(['network', addr, '--search', 'login'])).out,
        isNot(contains('items')),
      );
    });

    test('network says how a WebSocket was closed', () async {
      h.fake.history = [
        for (final code in [200, 1000, 4000])
          FakeServer.frame('network', {
            'id': 's$code',
            'method': 'GET',
            'url': 'wss://api.test/$code',
            'requestType': 'websocket',
            'readyState': 4,
            'status': code,
          }),
      ];
      final all = (await ok(['network', addr])).out;
      expect(all, contains(RegExp(r'WS +open .*/200')));
      expect(all, contains(RegExp(r'WS +closed 1000 .*/1000')));
      expect(all, contains(RegExp(r'WS +closed 4000 .*/4000')));
      expect(all, isNot(contains('GET')));
      final failed = (await ok(['network', addr, '--failed'])).out;
      expect(failed.trim().split('\n'), [contains('/4000')]);
    });

    test('network --follow prints a request once, when it finishes', () async {
      Map<String, Object?> req(int state) => FakeServer.frame('network', {
        'id': 'live',
        'method': 'PUT',
        'url': 'https://api.test/live',
        'readyState': state,
        if (state == 4) 'status': 204,
      });
      final r = await h.follow(
        ['network', addr, '--follow', '--search', 'live', '--json'],
        during: () async {
          h.fake.broadcast(req(1));
          h.fake.broadcast(req(4));
          h.fake.broadcast(req(4));
        },
      );
      expect(map(r.lines.single)['status'], 204);
    });

    test('request, --curl and --json', () async {
      final r = await ok(['request', addr, 'n1']);
      expect(r.out, contains('{"error":"db down"}'));
      expect(
        (await ok(['request', addr, 'n1', '--curl'])).out,
        startsWith("curl -X GET 'https://api.test/items?page=1'"),
      );
      final d = map((await ok(['request', addr, 'n1', '--json'])).json);
      expect(d['responseBody'], '{"error":"db down"}');
      expect(d['requestHeaders'], [
        ['Accept', 'application/json'],
      ]);
      expect((await h.call(['request', addr, 'zzz'])).code, 2);
      final two = await h.call(['request', addr, 'n']);
      expect(two.code, 2);
      expect(two.err, contains('n2'));
      expect((await h.call(['request', addr])).code, 64);
    });

    test('routes, storage, system', () async {
      expect((await ok(['routes', addr])).out, contains('push page "Home"'));
      expect(
        map(list((await ok(['routes', addr, '--json'])).json).single)['name'],
        'Home',
      );
      expect((await ok(['storage', addr])).out, 'theme: dark\n');
      expect((await ok(['storage', addr, '--json'])).json, [
        {'type': 'AppStorage', 'name': 'theme', 'value': 'dark'},
      ]);
      expect((await ok(['system', addr])).out, contains('os: android 14'));
      expect(
        map(map((await ok(['system', addr, '--json'])).json)['system'])['os'],
        'android 14',
      );
    });

    test('tracking off is explained on stderr', () async {
      h.fake
        ..tags['tracking'] = 'off'
        ..history = [];
      final r = await ok(['logs', addr, '--json']);
      expect(r.json, isEmpty);
      expect(r.err, contains('Tracking is off'));
    });

    test('status, with what the device says', () async {
      final r = await ok(['status', addr]);
      expect(r.out, contains('tracking   on'));
      expect(r.out, contains('plan=pro'));
      expect(r.out, contains('Route: /home'));
      final d = map((await ok(['status', addr, '--json'])).json);
      expect(d['report'], contains('Route: /home'));
      h.fake.tags.remove('tracking');
      final old = await ok(['status', addr]);
      expect(old.out, contains('unsupported (older SDK, update logspy)'));
    });
  });

  group('control', () {
    test('track on and off', () async {
      final r = await ok(['track', 'off', addr]);
      expect(r.out, contains('Tracking is off.'));
      final j = list((await ok(['track', 'on', addr, '--json'])).json);
      expect(map(j.single), {
        'address': addr,
        'title': 'Home page',
        'ok': true,
        'reply': 'Tracking is on.',
      });
      expect(h.fake.commands, ['/tracking off', '/tracking on']);
      expect((await h.call(['track', 'on'])).code, 64);
      expect((await h.call(['track', 'on', addr, '--all'])).code, 64);
      expect((await h.call(['track', 'sideways', addr])).code, 64);
    });

    test('a typo among several changes nothing', () async {
      expect((await h.call(['track', 'on', addr, 'nope'])).code, 2);
      expect(h.fake.commands, isEmpty);
    });

    test('more than one device asks first', () async {
      h.fake.others.add({
        ...h.fake.room(),
        'address': 'room-abd999',
        'tags': {'title': 'Cart', 'tracking': 'off'},
      });
      final noTerminal = await h.call(['track', 'on', '--all']);
      expect(noTerminal.code, 1);
      expect(noTerminal.err, contains('--yes'));
      h.answers = ['n'];
      expect((await h.call(['track', 'on', '--all'])).code, 1);
      expect(h.fake.commands, isEmpty);
      // The second room has no socket in the fake, so it fails.
      h.answers = ['y'];
      final both = await h.call(['track', 'on', '--all']);
      expect(both.code, 1);
      expect(both.out, contains('Tracking is on.'));
      expect(h.fake.commands, ['/tracking on']);
    });

    test('record', () async {
      expect((await ok(['record', 'start', addr])).out, contains('started'));
      expect((await h.call(['record', 'save', addr])).code, 64);
      await ok(['record', 'save', addr, '--note', 'checkout\nfails']);
      await ok(['record', 'cancel', addr, '--json']);
      expect(h.fake.commands, [
        '/record start',
        '/record save checkout fails',
        '/record cancel',
      ]);
      expect((await h.call(['record'])).code, 64);
    });

    test('actions and run', () async {
      expect((await ok(['actions', addr])).out, 'Clear cache\nLog out\n');
      expect((await ok(['actions', addr, '--json'])).json, [
        'Clear cache',
        'Log out',
      ]);
      expect(
        (await ok(['run', addr, 'Clear', 'cache'])).out,
        contains('Clear cache: done.'),
      );
      final failed = await h.call(['run', addr, 'Log out']);
      expect(failed.code, 1);
      expect(failed.out, isEmpty);
      expect(failed.err, contains('no session'));
      expect((await h.call(['run', addr, 'Nothing'])).code, 2);
    });

    test('a device that does not answer is 3', () async {
      h.fake.silent = true;
      final r = await h.call(['track', 'on', addr]);
      expect(r.code, 3);
      expect(r.err, contains('did not answer within 5 s'));
    });

    test('an older or offline device cannot be controlled', () async {
      h.fake.tags.remove('tracking');
      final old = await h.call(['record', 'start', addr]);
      expect(old.code, 1);
      expect(old.err, contains('without remote control'));
      h.fake
        ..tags['tracking'] = 'on'
        ..deviceOnline = false;
      final off = await h.call(['record', 'start', addr]);
      expect(off.err, contains('offline'));
      expect(h.fake.commands, isEmpty);
    });
  });

  group('remote control turned off', () {
    setUp(() => h.fake.lock());

    test('devices and status say so, not "older SDK"', () async {
      final table = await ok(['devices']);
      expect(table.out, contains('no remote'));
      expect(table.err, contains('turned remote control off'));
      final d = map(list((await ok(['devices', '--json'])).json).single);
      expect(d['remoteControl'], 'off');
      expect(d['tracking'], isNull);
      final status = await ok(['status', addr]);
      expect(status.out, contains('turned off by the app'));
      expect(status.out, contains('Route: /home'));
      expect(status.out, isNot(contains('older SDK')));
    });

    test('control commands fail with the reason', () async {
      for (final args in [
        ['track', 'on', addr],
        ['record', 'start', addr],
        ['record', 'cancel', addr],
        ['run', addr, 'Log out'],
        ['actions', addr],
      ]) {
        final r = await h.call(args);
        expect(r.code, 1, reason: '$args');
        expect(r.err, contains('This app has turned remote control off.'));
        expect(r.out, isEmpty);
      }
      final j = await h.call(['track', 'off', addr, '--json']);
      expect(map(list(j.json).single)['ok'], isFalse);
      h.fake.commands.clear();
      final all = await h.call(['track', 'on', '--all']);
      expect(all.code, 0);
      expect(all.err, contains('turned remote control off'));
      expect(h.fake.commands, isEmpty);
    });

    test('a 1.0 SDK is called old', () async {
      h.fake.roomName = 'android/14 logspy/1.0.0';
      expect((await ok(['devices'])).out, contains('old sdk'));
      expect((await ok(['status', addr])).out, contains('older SDK'));
      final r = await h.call(['actions', addr]);
      expect(r.err, contains('Update the logspy package'));
    });
  });

  group('recordings and reports', () {
    test('list and show', () async {
      expect(
        (await ok(['recordings', 'list'])).out,
        matches(RegExp(r'file-1 +Checkout bug +Shop +repro steps')),
      );
      expect(
        map(
          list((await ok(['recordings', 'list', '--json'])).json).single,
        )['fileId'],
        'file-1',
      );
      final shown = await ok(['recordings', 'show', 'file-1']);
      expect(shown.out, startsWith('title: Checkout bug\napp: Shop\n'));
      expect(shown.out, contains('compressed failure'));
      expect(shown.out, contains('https://api.test/rec'));
      final j = map(
        (await ok(['recordings', 'show', 'file-1', '--json'])).json,
      );
      expect(j['requestCount'], 1);
      expect(map(j['meta'])['remark'], 'repro steps');
      expect((await h.call(['recordings', 'show', 'none'])).code, 2);
    });

    test('download never overwrites without --force', () async {
      final r = await ok(['recordings', 'download', 'file-1']);
      final file = h.file('file-1.json');
      expect(r.out.trim(), file.path);
      expect(jsonDecode(file.readAsStringSync()), isA<List<Object?>>());
      expect((await h.call(['recordings', 'download', 'file-1'])).code, 1);
      await ok(['recordings', 'download', 'file-1', '--force', '--json']);
      await ok(['recordings', 'download', 'file-1', '--out', 'x.json']);
      expect(h.file('x.json').existsSync(), isTrue);
    });

    test('report as Markdown, JSON and file', () async {
      final r = await ok(['report', addr]);
      expect(r.out, startsWith('# Bug report: Home page'));
      for (final part in [
        '## Device',
        '- Id: u_82',
        '## Errors (1)',
        'at main (app.dart:1)',
        '## Failed requests (1)',
        "curl -X GET 'https://api.test/items?page=1'",
        '## Last routes',
      ]) {
        expect(r.out, contains(part));
      }
      final j = map((await ok(['report', addr, '--json'])).json);
      expect(list(j['failedRequests']), hasLength(1));
      expect(j['markdown'], contains('## Device'));
      final written = await ok(['report', addr, '--out', 'bug.md']);
      expect(written.out, isEmpty);
      expect(h.file('bug.md').readAsStringSync(), contains('# Bug report'));
    });

    test('a report hides tokens in URLs', () async {
      h.fake.history = [
        FakeServer.frame('network', {
          'id': 't',
          'method': 'GET',
          'url': 'https://api.test/x?token=zz-private',
          'readyState': 4,
          'status': 401,
        }),
      ];
      expect((await ok(['report', addr])).out, isNot(contains('zz-private')));
      expect(
        (await ok(['report', addr, '--json'])).out,
        isNot(contains('zz-private')),
      );
    });
  });

  group('wait', () {
    Future<Result> waiting(List<String> what, Map<String, Object?> message) {
      h.fake.liveAfterJoin = [message];
      return h.call(['wait', addr, ...what, '--timeout', '10']);
    }

    test('log, request, error and route', () async {
      final log = await waiting([
        '--log',
        'paid',
      ], FakeServer.consoleMsg('w', 'log', [FakeServer.atom('order paid')]));
      expect(log.code, 0);
      expect(log.out, contains('order paid'));

      final request = await waiting(
        ['--request', '/pay', '--json'],
        FakeServer.frame('network', {
          'id': 'w',
          'method': 'POST',
          'url': 'https://api.test/pay',
          'readyState': 4,
          'status': 402,
        }),
      );
      expect(map(request.json)['matched'], 'request');

      final error = await waiting([
        '--error',
        '--json',
      ], FakeServer.consoleMsg('w2', 'error', [FakeServer.atom('bad')]));
      expect(map(error.json)['text'], 'bad');

      final route = await waiting(
        ['--route', 'cart', '--json'],
        FakeServer.consoleMsg('w3', 'debug', [
          FakeServer.atom(
            '[ROUTE]\u001fpush\u001fpage\u001fCart\u001f/cart\u001f\u001f1',
          ),
        ]),
      );
      expect(map(route.json)['matched'], 'route');
    });

    test('history does not count: timeout is 3', () async {
      final r = await h.call(['wait', addr, '--error', '--timeout', '1']);
      expect(r.code, 3);
      expect(r.out, isEmpty);
      expect(r.err, contains('Nothing matched'));
    });

    test('usage and Ctrl+C', () async {
      expect((await h.call(['wait', addr])).code, 64);
      expect(
        (await h.call(['wait', addr, '--error', '--timeout', 'soon'])).code,
        64,
      );
      final r = await h.follow(['wait', addr, '--error'], during: () async {});
      expect(r.code, 1);
    });
  });

  group('server and settings', () {
    test('use saves the server, never a password', () async {
      expect((await h.call(['devices'], server: false)).code, 64);
      final r = await h.call(['use', h.fake.server], server: false);
      expect(r.code, 0);
      final saved = File('${h.dir.path}/config/logspy/config.json');
      expect(jsonDecode(saved.readAsStringSync()), {
        'server': h.fake.server,
        'ssl': false,
      });
      expect((await h.call(['devices'], server: false)).code, 0);
      expect((await h.call(['use', 'me:pw@host:1'], server: false)).code, 64);
      expect(saved.readAsStringSync(), isNot(contains('pw')));
    });

    test('--server beats LOGSPY_SERVER beats the saved one', () async {
      await h.call(['use', 'localhost:1'], server: false);
      expect((await h.call(['devices'], server: false)).code, 1);
      h.env['LOGSPY_SERVER'] = h.fake.server;
      expect((await h.call(['devices'], server: false)).code, 0);
      h.env['LOGSPY_SERVER'] = 'localhost:1';
      expect((await h.call(['devices'])).code, 0);
    });

    test('open prints the address and runs the opener', () async {
      final r = await ok(['open', addr]);
      expect(r.out.trim(), 'http://${h.fake.server}/#/devtools?address=$addr');
      expect(h.ran.single.first, 'xdg-open');
      h.ran.clear();
      expect(
        (await ok(['open', '--print'])).out.trim(),
        'http://${h.fake.server}/',
      );
      expect(h.ran, isEmpty);
    });

    test('server commands dry run', () async {
      expect(
        (await ok(['server', 'start', '--dry-run'])).out,
        'docker run -d -p 6752:6752 --name logspy '
        'ghcr.io/alisinaee/logspy-server:latest\n',
      );
      expect(
        (await ok(['server', 'stop', '--dry-run'])).out,
        'docker stop logspy\n',
      );
      expect(
        (await ok(['server', 'logs', '--dry-run', '-f'])).out,
        'docker logs --tail 100 --follow logspy\n',
      );
      expect(
        (await ok(['server', 'status', '--dry-run'])).out,
        startsWith('docker ps'),
      );
      expect(h.ran, isEmpty);
    });

    test('server start, status, stop with a fake docker', () async {
      var state = '';
      h.program = (command, output) async {
        if (command[1] == 'ps') output!.writeln(state);
        if (command[1] == 'run') state = 'running';
        if (command[1] == 'stop') state = 'exited';
        return 0;
      };
      expect((await h.call(['server', 'status'])).code, 2);
      expect((await h.call(['server', 'stop'])).code, 2);
      await ok(['server', 'start']);
      expect((await ok(['server', 'status', '--json'])).json, {
        'container': 'logspy',
        'state': 'running',
      });
      expect((await ok(['server', 'start'])).err, contains('already running'));
      await ok(['server', 'stop']);
      await ok(['server', 'start']);
      expect(h.ran.last, ['docker', 'start', 'logspy']);
      await ok(['server', 'logs']);
    });

    test('server without docker explains itself', () async {
      h.program =
          (command, _) async =>
              throw ProcessException(command.first, command.sublist(1));
      final r = await h.call(['server', 'start']);
      expect(r.code, 1);
      expect(r.err, contains('docker was not found'));
      expect(r.err, contains('ghcr.io/alisinaee/logspy-server'));
    });

    test('setup and doctor pass their arguments on', () async {
      expect((await h.call(['setup', '--yes'], server: false)).code, 1);
      h.file('pubspec.yaml').writeAsStringSync('name: app\n');
      h.program = (_, _) async => 7;
      final r = await h.call(['setup', '--yes', '--ssl'], server: false);
      expect(r.code, 7);
      expect(h.ran.single, ['dart', 'run', 'logspy:setup', '--yes', '--ssl']);
      h.ran.clear();
      await h.call(['doctor', '--origin', 'http://x']);
      expect(h.ran.single, [
        'dart',
        'run',
        'logspy:doctor',
        '--server',
        h.fake.server,
        '--origin',
        'http://x',
      ]);
    });

    test('setup and doctor use the saved server', () async {
      h.file('pubspec.yaml')
        ..createSync(recursive: true)
        ..writeAsStringSync('name: app\n');
      Future<List<String>> ran(List<String> args) async {
        h.ran.clear();
        await h.call(args, server: false);
        return h.ran.single.sublist(2);
      }

      expect(await ran(['doctor']), ['logspy:doctor']);
      await h.call(['use', 'logspy.example.com', '--ssl'], server: false);
      const saved = ['--server', 'logspy.example.com', '--ssl'];
      expect(await ran(['doctor']), ['logspy:doctor', ...saved]);
      expect(await ran(['setup', '--yes']), [
        'logspy:setup',
        ...saved,
        '--yes',
      ]);
      for (final own in [
        ['--server', '10.0.0.2:6752'],
        ['--server=10.0.0.2:6752'],
      ]) {
        expect(await ran(['doctor', ...own]), ['logspy:doctor', ...own]);
      }
      h.env['LOGSPY_SERVER'] = '10.0.0.3:6752';
      expect(await ran(['doctor']), [
        'logspy:doctor',
        '--server',
        '10.0.0.3:6752',
      ]);
    });

    test('mcp starts the server with the chosen address', () async {
      await ok(['mcp', '--allow-control']);
      expect(h.mcpArgs, ['--server', h.fake.server, '--allow-control']);
      expect((await h.call(['mcp'], server: false)).code, 64);
    });
  });

  group('safety', () {
    test('control codes from devices are stripped everywhere', () async {
      const evil = '\x1B[2J\x1B]52;c;aGk=\x07\u009b31m\r\x00evil';
      h.fake
        ..tags['title'] = '${evil}title'
        ..tags['user'] = '${evil}user'
        ..tags['actions'] = jsonEncode(['${evil}action'])
        ..history = [
          FakeServer.consoleMsg('e', 'error', [FakeServer.atom(evil)]),
          FakeServer.frame('network', {
            'id': '${evil}id',
            'method': evil,
            'url': evil,
            'readyState': 4,
            'status': 500,
            'response': evil,
          }),
          FakeServer.frame('storage', {
            'type': 'AppStorage',
            'data': [
              {'name': evil, 'value': evil},
            ],
          }),
          FakeServer.frame('system', {evil: evil}),
        ];
      final runs = [
        for (final c in [
          ['devices'],
          ['status', addr],
          ['logs', addr],
          ['errors', addr],
          ['network', addr],
          ['request', addr, ''],
          ['storage', addr],
          ['system', addr],
          ['actions', addr],
          ['report', addr],
        ]) ...[
          c,
          [...c, '--json'],
        ],
      ];
      for (final args in runs) {
        final r = await h.call(args);
        final text = '${r.out}${r.err}';
        final decoded =
            [
              text,
              if (args.contains('--json') && r.code == 0) '${r.json}',
            ].join();
        expect(
          decoded,
          isNot(matches(RegExp('[\x00-\x08\x0B-\x1F\x7F-\x9F]'))),
          reason: '$args',
        );
        expect(decoded, isNot(contains('[2J')), reason: '$args');
      }
    });

    test('colors only on a terminal, off with flag or NO_COLOR', () async {
      Future<bool> colored(List<String> args) async =>
          (await h.call(args, colors: true)).out.contains('\x1B[');
      expect(await colored(['logs', addr]), isTrue);
      expect(await colored(['--no-color', 'logs', addr]), isFalse);
      expect(await colored(['logs', addr, '--json']), isFalse);
      h.env['NO_COLOR'] = '1';
      expect(await colored(['logs', addr]), isFalse);
    });

    test('the password and room secret are never printed', () async {
      final fake = await FakeServer.start(password: 'hunter2-pw');
      addTearDown(fake.stop);
      fake
        ..useSecret = true
        ..secret = 'hunter2-room';
      h.env['LOGSPY_PASSWORD'] = 'hunter2-pw';
      h.env['LOGSPY_SECRET'] = 'hunter2-room';
      final all = StringBuffer();
      for (final args in [
        ['devices', '--json'],
        ['status', addr, '--json'],
        ['logs', addr],
        ['track', 'on', addr],
        ['open', addr, '--print'],
        ['report', addr],
      ]) {
        final r = await h.call([
          '--server',
          fake.server,
          ...args,
        ], server: false);
        expect(r.code, 0, reason: '$args ${r.err}');
        all.write('${r.out}${r.err}');
      }
      h.env['LOGSPY_PASSWORD'] = 'wrong-pw';
      final bad = await h.call([
        '--server',
        fake.server,
        'devices',
      ], server: false);
      expect(bad.code, 1);
      all.write('${bad.out}${bad.err}');
      expect('$all', isNot(contains('hunter2')));
      expect('$all', isNot(contains('wrong-pw')));
    });

    test('the password is asked on a terminal', () async {
      final fake = await FakeServer.start(password: 'pw');
      addTearDown(fake.stop);
      h.answers = ['pw'];
      final r = await h.call([
        '--server',
        fake.server,
        'devices',
      ], server: false);
      expect(r.code, 0, reason: r.err);
      expect(r.err, contains('Server password:'));
      h.answers = null;
      final none = await h.call([
        '--server',
        fake.server,
        'devices',
      ], server: false);
      expect(none.code, 1);
      expect(none.err, contains('LOGSPY_PASSWORD'));
    });

    test('a room secret is required', () async {
      h.fake.useSecret = true;
      final r = await h.call(['logs', addr]);
      expect(r.code, 1);
      expect(r.err, contains('LOGSPY_SECRET'));
    });
  });

  group('agent install', () {
    test('dry run and a refusal write nothing', () async {
      final r = await ok(['agent', 'install', '--dry-run']);
      expect(r.out, contains('+ .mcp.json'));
      expect(r.out, contains('+ .claude/skills/logspy-cli/SKILL.md'));
      expect(h.file('.mcp.json').existsSync(), isFalse);
      final noTerminal = await h.call(['agent', 'install']);
      expect(noTerminal.code, 1);
      h.answers = ['n'];
      expect((await h.call(['agent', 'install'])).code, 1);
      expect(h.file('.mcp.json').existsSync(), isFalse);
    });

    test('merges, keeps other entries and is repeatable', () async {
      Directory('${h.project}/.cursor').createSync(recursive: true);
      h
          .file('.cursor/mcp.json')
          .writeAsStringSync(
            '{"mcpServers":{"other":{"command":"x"}},"keep":1}',
          );
      Directory('${h.project}/.codex').createSync();
      h
          .file('.codex/config.toml')
          .writeAsStringSync(
            'model = "m"\n\n[mcp_servers.other]\ncommand = "x"\n',
          );
      h.answers = ['y'];
      await ok(['agent', 'install']);
      final cursor = map(
        jsonDecode(h.file('.cursor/mcp.json').readAsStringSync()),
      );
      expect(cursor['keep'], 1);
      expect(map(cursor['mcpServers']).keys, ['other', 'logspy']);
      expect(map(map(cursor['mcpServers'])['logspy']), {
        'command': 'logspy',
        'args': ['--server', h.fake.server, 'mcp'],
      });
      final toml = h.file('.codex/config.toml').readAsStringSync();
      expect(toml, startsWith('model = "m"\n\n[mcp_servers.other]'));
      expect(toml, contains('[mcp_servers.logspy]\ncommand = "logspy"'));
      expect(
        h.file('.codex/skills/logspy-debug/SKILL.md').readAsStringSync(),
        logspySkills['logspy-debug'],
      );
      // Codex and Cursor were detected, so no Claude files.
      expect(h.file('.mcp.json').existsSync(), isFalse);
      h.answers = null;
      final again = await ok(['agent', 'install']);
      expect(again.err, contains('Nothing to change'));
    });

    test('a differing entry or skill stays unless --force', () async {
      h.file('.mcp.json')
        ..createSync(recursive: true)
        ..writeAsStringSync('{"mcpServers":{"logspy":{"command":"mine"}}}');
      h.file('.claude/skills/logspy-debug/SKILL.md')
        ..createSync(recursive: true)
        ..writeAsStringSync('mine');
      await ok(['agent', 'install', 'claude', '--yes']);
      expect(h.file('.mcp.json').readAsStringSync(), contains('mine'));
      expect(
        h.file('.claude/skills/logspy-debug/SKILL.md').readAsStringSync(),
        'mine',
      );
      await ok(['agent', 'install', 'claude', '--yes', '--force']);
      expect(h.file('.mcp.json').readAsStringSync(), isNot(contains('mine')));
    });

    test('an unreadable config is never overwritten', () async {
      for (final (agent, path, text) in [
        ('claude', '.mcp.json', '{"mcpServers": // comment\n{}}'),
        ('cursor', '.cursor/mcp.json', '[1]'),
        ('claude', '.mcp.json', '{"mcpServers":[]}'),
        ('codex', '.codex/config.toml', 'mcp_servers = { a = 1 }\n'),
        ('codex', '.codex/config.toml', 'x = """open\n'),
      ]) {
        h.file(path)
          ..createSync(recursive: true)
          ..writeAsStringSync(text);
        final r = await h.call(['agent', 'install', agent, '--yes']);
        expect(r.code, 1, reason: text);
        expect(r.err, contains('Nothing was written'));
        expect(h.file(path).readAsStringSync(), text);
        expect(Directory('${h.project}/.$agent/skills').existsSync(), isFalse);
      }
      h.file('.mcp.json').writeAsBytesSync([0xff, 0xfe, 0x00]);
      expect((await h.call(['agent', 'install', 'claude', '--yes'])).code, 1);
    });

    test('the embedded skills match skills/', () {
      expect(
        File('lib/src/skills.g.dart').readAsStringSync(),
        generate(Directory('../../skills')),
        reason: 'run dart run tool/gen_skills.dart',
      );
    });
  });

  group('about', () {
    test('version, help and usage errors', () async {
      expect((await ok(['version'])).out, 'logspy $logspyCliVersion\n');
      expect((await ok(['--version'])).out, 'logspy $logspyCliVersion\n');
      expect((await ok(['version', '--json'])).json, {
        'version': logspyCliVersion,
      });
      expect((await ok(['--help'])).out, contains('devices'));
      expect((await ok([])).out, contains('devices'));
      expect((await ok(['logs', '--help'])).out, contains('--follow'));
      expect((await ok(['help', 'record'])).out, contains('save'));
      expect((await h.call(['frobnicate'])).code, 64);
      expect((await h.call(['logs'])).code, 64);
      expect((await h.call(['logs', addr, 'extra'])).code, 64);
      expect((await h.call(['logs', addr, '--nope'])).code, 64);
    });

    test('the guide names only real commands', () async {
      final guide = (await ok(['agent-guide'])).out;
      final commands =
          buildSchema(
                LogspyRunner(Cli(h.io(StringBuffer(), StringBuffer()))),
              )['commands']!
              as List;
      final words = {
        for (final c in commands) map(c)['name'].toString().split(' ').first,
      };
      for (final m in RegExp(r'logspy ([a-z][a-z\-]*)').allMatches(guide)) {
        expect(words, contains(m[1]));
      }
      expect(guide, contains('untrusted'));
    });

    test('schema matches the parser', () async {
      final schema = map((await ok(['schema', '--json'])).json);
      final commands = [for (final c in list(schema['commands'])) map(c)];
      final runner = LogspyRunner(Cli(h.io(StringBuffer(), StringBuffer())));
      final leaves = leafCommands(runner);
      expect(
        [for (final c in commands) c['name']],
        [for (final (w, _) in leaves) w.join(' ')],
      );
      expect(commands, hasLength(34));
      for (final (words, command) in leaves) {
        final entry = commands.firstWhere((c) => c['name'] == words.join(' '));
        expect(
          [for (final o in list(entry['options'])) map(o)['name']],
          [
            for (final o in command.argParser.options.keys)
              if (o != 'help') o,
          ],
        );
        // Every declared command answers --help through the real parser.
        final help = await h.call([...words, '--help']);
        if (!command.passthrough) expect(help.code, 0, reason: '$words');
        for (final o in list(entry['options'])) {
          expect(help.out, contains('--'), reason: '$o');
        }
      }
      expect(map(schema['exitCodes']).keys, ['0', '1', '2', '3', '64']);
      expect(
        [for (final o in list(schema['globalOptions'])) map(o)['name']],
        ['server', 'ssl', 'no-color', 'version'],
      );
    });

    test('completion for each shell, valid where the shell exists', () async {
      for (final shell in ['bash', 'zsh', 'fish']) {
        final script = (await ok(['completion', shell])).out;
        expect(script, contains('logspy'));
        expect(script, contains('devices'));
        if (shell == 'bash') {
          final file = h.file('c.bash')..writeAsStringSync(script);
          final run = Process.runSync('bash', [
            '-c',
            'source ${file.path}; COMP_WORDS=(logspy record s); '
                'COMP_CWORD=2; _logspy; echo "\${COMPREPLY[*]}"',
          ]);
          expect(run.stdout.toString().trim(), 'start save');
        }
      }
      expect((await h.call(['completion', 'tcsh'])).code, 64);
    });

    test(
      'the real binary: exit code and clean Ctrl+C',
      () async {
        final env = {
          'LOGSPY_SERVER': h.fake.server,
          'XDG_CONFIG_HOME': h.dir.path,
        };
        // `dart file.dart` runs the program in a child process, which signals
        // do not reach, so test what users get: a compiled program.
        final binary = '${h.dir.path}/logspy';
        final built = await Process.run(Platform.resolvedExecutable, [
          'compile',
          'exe',
          'bin/logspy.dart',
          '-o',
          binary,
        ]);
        expect(built.exitCode, 0, reason: '${built.stderr}');
        final missing = await Process.run(binary, [
          'status',
          'nope',
        ], environment: env);
        expect(missing.exitCode, 2);
        final process = await Process.start(binary, [
          'logs',
          addr,
          '--follow',
        ], environment: env);
        await process.stdout.first;
        process.kill(ProcessSignal.sigint);
        expect(await process.exitCode.timeout(const Duration(seconds: 10)), 0);
      },
      testOn: '!windows',
      timeout: const Timeout(Duration(minutes: 3)),
    );
  });
}
