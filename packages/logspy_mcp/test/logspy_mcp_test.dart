import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dart_mcp/server.dart';
import 'package:dart_mcp/stdio.dart';
import 'package:logspy_mcp/src/api.dart';
import 'package:logspy_mcp/src/device.dart';
import 'package:logspy_mcp/src/format.dart';
import 'package:logspy_mcp/src/recording.dart';
import 'package:logspy_mcp/src/server.dart';
import 'package:logspy_mcp/src/session.dart';
import 'package:logspy_mcp/src/tools.dart';
import 'package:test/test.dart';

import 'fake_server.dart';

const addr = 'room-abc123';

void main() {
  late FakeServer fake;
  late LogspyApi api;
  late SessionManager sessions;
  late LogspyTools tools;

  Future<void> boot({
    String? serverPassword,
    String? clientPassword,
    Duration idle = const Duration(minutes: 10),
  }) async {
    fake = await FakeServer.start(password: serverPassword);
    api = LogspyApi(server: fake.server, password: clientPassword);
    sessions = SessionManager(api, idleTimeout: idle);
    tools = LogspyTools(api, sessions);
  }

  Future<void> shutdown() async {
    await sessions.dispose();
    api.close();
    await fake.stop();
  }

  group('without auth', () {
    setUp(boot);
    tearDown(shutdown);

    test('list_devices', () async {
      final out = await tools.listDevices({});
      expect(out, contains('address: $addr'));
      expect(out, contains('project: shop'));
      expect(out, contains('title: Home page'));
      expect(out, contains('device: Pixel 8'));
      expect(out, contains('os: android 14'));
      expect(out, contains('sdk: logspy 1.0.0-beta.1'));
      expect(out, contains('debugger connected: true'));
      expect(
        await tools.listDevices({'project': 'other'}),
        contains('No devices'),
      );
    });

    test('os and sdk from browser user agent', () {
      const ua = 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)';
      expect(LogspyTools.osOf(ua), 'ios');
      expect(LogspyTools.sdkOf(ua), 'browser');
    });

    test('os, sdk and remoteControl for multi-stack SDKs', () {
      final cases = <(String, String, String)>[
        ('web/0 logspy-js/1.2.0', 'web 0', 'logspy-js 1.2.0'),
        ('ios/18.0 logspy-swift/1.2.0', 'ios 18.0', 'logspy-swift 1.2.0'),
        ('ipados/18.0 logspy-swift/1.2.0', 'ipados 18.0', 'logspy-swift 1.2.0'),
        (
          'android/15 logspy-android/1.2.0',
          'android 15',
          'logspy-android 1.2.0',
        ),
        ('ios/18.0 logspy-rn/1.2.0', 'ios 18.0', 'logspy-rn 1.2.0'),
      ];
      for (final (roomName, expectedOs, expectedSdk) in cases) {
        expect(LogspyTools.osOf(roomName), expectedOs);
        expect(LogspyTools.sdkOf(roomName), expectedSdk);
        final offDevice = LogspyDevice.fromRoom({
          'address': 'r1',
          'name': roomName,
          'tags': {'name': roomName},
        });
        expect(offDevice.remoteControl, RemoteControl.off);
        final onDevice = LogspyDevice.fromRoom({
          'address': 'r2',
          'name': roomName,
          'tags': {'name': roomName, 'tracking': 'on'},
        });
        expect(onDevice.remoteControl, RemoteControl.on);
      }
    });

    test('join sends only debugger-online and refresh', () async {
      await tools.readConsole({'address': addr});
      final sent =
          fake.received
              .where((f) => f['type'] == 'message')
              .map((f) => ((f['content'] as Map)['data'] as Map))
              .toList();
      expect(sent.map((d) => d['type']), [
        'debugger-online',
        'refresh',
        'refresh',
      ]);
      expect(sent.map((d) => d['data']).skip(1), ['system', 'AppStorage']);
      expect(sent.first['data'], {'latestId': ''});
      expect(
        fake.received.any(
          (f) =>
              (f['content'] is Map) &&
              ((f['content'] as Map)['data'] is Map) &&
              ((f['content'] as Map)['data'] as Map)['type'] == 'debug',
        ),
        isFalse,
      );
      expect(fake.lastSocketQuery, contains('userId=Debugger'));
    });

    test('read_console with filters and limit', () async {
      final all = await tools.readConsole({'address': addr});
      expect(all, contains('LOG hello 42'));
      expect(all, contains('WARN Object {a: 1}'));
      expect(all.indexOf('hello'), lessThan(all.indexOf('boom')));
      final errs = await tools.readConsole({'address': addr, 'level': 'error'});
      expect(errs, contains('boom TypeError: x is null'));
      expect(errs, isNot(contains('hello')));
      final found = await tools.readConsole({
        'address': addr,
        'search': 'HELLO',
      });
      expect(found, contains('hello'));
      final one = await tools.readConsole({'address': addr, 'limit': 1});
      expect(one, contains('Showing 1 of 4'));
      expect(
        () => tools.readConsole({'address': addr, 'level': 'loud'}),
        throwsA(isA<LogspyException>()),
      );
    });

    test('read_errors has stacks', () async {
      final out = await tools.readErrors({'address': addr});
      expect(out, contains('at main (app.dart:1)'));
      expect(out, contains('route: /home'));
    });

    test('read_network and get_request', () async {
      final all = await tools.readNetwork({'address': addr});
      expect(
        all,
        contains(
          'GET 500 250ms https://api.test/items?page=1 '
          'FAILED (id: n1)',
        ),
      );
      expect(all, contains('POST 200 80ms https://api.test/login (id: n2)'));
      expect('n1'.allMatches(all).length, 1, reason: 'latest state per id');
      final failed = await tools.readNetwork({
        'address': addr,
        'failed_only': true,
      });
      expect(failed, contains('n1'));
      expect(failed, isNot(contains('n2')));
      expect(
        await tools.readNetwork({'address': addr, 'search': 'login'}),
        isNot(contains('n1')),
      );

      final detail = await tools.getRequest({'address': addr, 'id': 'n1'});
      expect(detail, contains('status: 500 Server Error'));
      expect(detail, contains('Accept: application/json'));
      expect(detail, contains('{"error":"db down"}'));
      expect(detail, contains("curl -X GET 'https://api.test/items?page=1'"));

      final post = await tools.getRequest({'address': addr, 'id': 'n2'});
      expect(post, contains('truncated'));
      expect(post, contains(r"""--data-raw '{"user":"o'\''neil"}'"""));
      expect(post.length, lessThan(25000));

      expect(
        () => tools.getRequest({'address': addr, 'id': 'zzz'}),
        throwsA(isA<LogspyException>()),
      );
    });

    test('read_routes', () async {
      final out = await tools.readRoutes({'address': addr});
      expect(out, contains('push page "Home" /home json: http://x/j.json'));
    });

    List<Map<String, Object?>> busyHistory() => [
      FakeServer.consoleMsg('step', 'debug', [
        FakeServer.atom(
          '[ROUTE]\u001fpush\u001fpage\u001fCart\u001f/cart\u001f\u001f1',
        ),
      ]),
      FakeServer.consoleMsg('bad', 'error', [FakeServer.atom('early boom')]),
      for (var i = 0; i < maxConsole + 100; i++)
        FakeServer.consoleMsg('p$i', 'log', [FakeServer.atom('plain $i')]),
    ];

    test('plain lines do not push out page steps and errors', () async {
      fake.history = busyHistory();

      Future<void> check() async {
        final routes = await tools.readRoutes({'address': addr});
        expect(routes, contains('Showing 1 of 1 navigation step(s)'));
        expect(routes, contains('push page "Cart" /cart'));
        final errors = await tools.readErrors({'address': addr});
        expect(errors, contains('Showing 1 of 1 error(s)'));
        expect(errors, contains('early boom'));
        final console = await tools.readConsole({'address': addr, 'limit': 1});
        expect(console, contains('Showing 1 of $maxConsole console line(s)'));
        expect(console, contains('plain ${maxConsole + 99}'));
        expect(
          await tools.readConsole({'address': addr, 'search': 'early boom'}),
          contains('No matching'),
        );
      }

      await check();
      // The device joins again and sends its history again.
      fake.presence('leave', 'dev1');
      fake.presence('join', 'dev1');
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(
        fake.received.where((f) => '$f'.contains('debugger-online')),
        hasLength(2),
      );
      await check();
    });

    test('kept page steps and errors have limits of their own', () {
      final cache = RoomCache();
      Map<String, Object?> line(String id, String level, String text) => {
        'id': id,
        'logType': level,
        'logs': [FakeServer.atom(text)],
      };
      cache.addConsole(
        line(
          'step',
          'debug',
          '[ROUTE]\u001fpush\u001fpage\u001fA\u001f/a\u001f\u001f1',
        ),
      );
      for (var i = 0; i < maxKept + 10; i++) {
        cache.addConsole(line('e$i', 'error', 'error $i'));
      }
      for (var i = 0; i < maxConsole; i++) {
        cache.addConsole(line('p$i', 'log', 'plain $i'));
      }
      expect(cache.console, hasLength(maxConsole));
      expect(cache.stepsAndErrors.map((c) => c['id']), [
        'step',
        for (var i = 10; i < maxKept + 10; i++) 'e$i',
      ]);
    });

    test('read_system', () async {
      final out = await tools.readSystem({'address': addr});
      expect(out, contains('device.model: Pixel 8'));
      expect(out, contains('os: android 14'));
      expect(out, contains('theme: dark'));
    });

    test('live broadcast lands in the cache', () async {
      await tools.readConsole({'address': addr});
      fake.broadcast(
        FakeServer.consoleMsg('c9', 'info', [
          FakeServer.atom('late line'),
        ], offset: 9000),
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(await tools.readConsole({'address': addr}), contains('late line'));
      expect(sessions.openCount, 1);
    });

    test('unknown device is a readable error', () async {
      await expectLater(
        tools.readConsole({'address': 'nope'}),
        throwsA(
          isA<LogspyException>().having(
            (e) => e.message,
            'message',
            contains('list_devices'),
          ),
        ),
      );
    });

    test('address prefix and #suffix resolve', () async {
      expect(
        await tools.readSystem({'address': 'room-abc#x'}),
        contains('os: android 14'),
      );
    });

    test('offline device says so', () async {
      fake.deviceOnline = false;
      final out = await tools.readConsole({'address': addr});
      expect(out, contains('No matching'));
      expect(out, contains('offline'));
    });

    test('list_recordings', () async {
      final out = await tools.listRecordings({});
      expect(out, contains('fileId: file-1'));
      expect(out, contains('title: Checkout bug'));
      expect(out, contains('app: Shop'));
      expect(out, contains('note: repro steps'));
      expect(out, contains('device: android/16 logspy/1.1.1'));
    });

    test('a recording without a title of its own has that of the app', () {
      final recording = LogspyRecording.fromLog({
        'fileId': 'f',
        'tags': [
          {'key': 'title', 'value': 'Shop'},
          {'key': 'logTitle', 'value': ''},
        ],
      });
      expect((recording.title, recording.app), ('Shop', 'Shop'));
      expect(LogspyRecording.fromLog({'name': 'log-1'}).title, 'log-1');
    });

    test('get_recording decodes compressed and plain items', () async {
      final out = await tools.getRecording({'file_id': 'file-1'});
      expect(
        out,
        contains('title: Checkout bug\napp: Shop\nremark: repro steps'),
      );
      expect(out, contains('console: 2 line(s), 1 error(s)'));
      expect(out, contains('network: 1 request(s), 1 failed'));
      expect(out, contains('ERROR compressed failure'));
      expect(out, contains('INFO plain line'));
      expect(out, contains('404'));
      final consoleOnly = await tools.getRecording({
        'file_id': 'file-1',
        'types': ['console'],
      });
      expect(consoleOnly, isNot(contains('## Network')));
      await expectLater(
        tools.getRecording({'file_id': 'missing'}),
        throwsA(isA<LogspyException>()),
      );
    });

    test('runTool maps failures to tool errors', () async {
      final res = await runTool(tools.readConsole, {'address': 'nope'});
      expect(res.isError, isTrue);
      final bad = await runTool((_) => throw StateError('x'), {});
      expect(bad.isError, isTrue);
    });
  });

  group('join', () {
    setUp(boot);
    tearDown(shutdown);

    Future<String> failure() async {
      final res = await runTool(tools.readConsole, {'address': addr});
      expect(res.isError, isTrue);
      return (res.content.single as TextContent).text;
    }

    test('a failed join never shows the URL or the secret', () async {
      fake
        ..useSecret = true
        ..secret = 'S3CRET-value'
        ..refuseJoin = true;
      final locked = LogspyTools(
        api,
        SessionManager(api, roomSecret: 'S3CRET-value'),
      );
      addTearDown(locked.sessions.dispose);
      final res = await runTool(locked.readConsole, {'address': addr});
      expect(res.isError, isTrue);
      final text = (res.content.single as TextContent).text;
      expect(text, contains('Could not join the room'));
      expect(text, isNot(contains('S3CRET')));
      expect(text, isNot(contains('secret=')));
      expect(text, isNot(contains('ws://')));
    });

    test('a failed join is not cached', () async {
      fake.refuseJoin = true;
      await failure();
      expect(sessions.openCount, 0);
      fake.refuseJoin = false;
      expect(await tools.readConsole({'address': addr}), contains('hello'));
    });

    test('a rejected join is an error and is not cached', () async {
      fake.rejectJoin = true;
      expect(await failure(), contains('Could not join the room'));
      expect(sessions.openCount, 0);
      fake.rejectJoin = false;
      expect(await tools.readConsole({'address': addr}), contains('hello'));
    });

    test('a call during another call waits for the same session', () async {
      fake.replyDelay = const Duration(milliseconds: 300);
      final first = tools.readConsole({'address': addr});
      while (sessions.openCount == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      final second = await tools.readConsole({'address': addr});
      expect(second, contains('hello'));
      expect(await first, contains('hello'));
      expect(fake.sockets, hasLength(1));
    });

    test('a large request body is left out of the cURL', () async {
      fake.extra = [
        FakeServer.frame('network', {
          'id': 'big',
          'method': 'POST',
          'url': 'https://api.test/upload',
          'readyState': 4,
          'status': 200,
          'postData': 'y' * 100000,
        }),
      ];
      final out = await tools.getRequest({'address': addr, 'id': 'big'});
      expect(out.length, lessThan(25000));
      final curl = out.substring(out.indexOf('--- cURL'));
      expect(curl, isNot(contains('--data-raw')));
      expect(curl, isNot(contains('yyy')));
      expect(curl, contains('# Request body (100000 bytes) left out'));
    });
  });

  test('log lines hide secrets and tokens', () {
    expect(
      redact('uri = ws://h/join?address=a&secret=S3 Authorization: Bearer t.k'),
      'uri = ws://h/join?address=a&secret=*** Authorization: Bearer ***',
    );
    expect(redact('serving https://me:pw@h:1'), 'serving https://***@h:1');
    expect(
      redact('Basic dXNlcjpwYXNz api_key=XYZ Cookie: sid=123\nX-Api-Key: k999'),
      'Basic *** api_key=*** Cookie: sid=123\nX-Api-Key: ***',
    );
    expect(
      redact(
        'Cookie: sid=123\nAuthorization: CustomToken\neyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.abcDEF123456',
      ),
      'Cookie: ***\nAuthorization: ***\n***',
    );
  });

  test('secret headers inside a cURL command are hidden too', () {
    final curl = curlFor({
      'method': 'GET',
      'url': 'https://a.test/x',
      'requestHeader': [
        ['X-Api-Key', 'SECRET1'],
        ['cookie', "sid=SECRET2; b='SECRET3'"],
        ['authorization', 'Token SECRET4'],
        ['Authorization', 'Bearer SECRET5'],
        ['accept', 'text/html'],
      ],
    });
    expect(
      redact(curl),
      "curl -X GET 'https://a.test/x' -H 'X-Api-Key: ***' -H 'cookie: ***' "
      "-H 'authorization: ***' -H 'Authorization: Bearer ***' "
      "-H 'accept: text/html'",
    );
    const hidden = "-H 'cookie: <redacted>' -H 'x: 1'";
    expect(redact(hidden), hidden);
  });

  test('the library exports only the entry point', () {
    final lib = File('lib/logspy_mcp.dart').readAsStringSync();
    expect(lib, isNot(contains(RegExp(r'^export ', multiLine: true))));
  });

  group('recording decode', () {
    test('plain, compressed and broken data', () {
      final packed = latin1.decode(
        zlib.encode(utf8.encode(jsonEncode({'a': 'é'}))),
      );
      expect(decodeItemData(packed), {'a': 'é'});
      expect(decodeItemData({'b': 1}), {'b': 1});
      expect(decodeItemData('not zlib'), isNull);
      expect(() => decodeRecording({'x': 1}), throwsA(isA<LogspyException>()));
    });

    test('compressed item over the size cap is rejected safely', () {
      final huge = latin1.decode(
        zlib.encode(utf8.encode(jsonEncode({'a': 'x' * 50000}))),
      );
      expect(decodeItemData(huge, maxBytes: 1024), isNull);
    });
  });

  group('formatting', () {
    test('atoms and route marker', () {
      expect(renderAtom({'type': 'null', 'value': null}), 'null');
      expect(renderAtom({'type': 'boolean', 'value': true}), 'true');
      expect(renderAtom({'type': 'atom', 'value': 'Array(3)'}), 'Array(3)');
      final step = RouteStep.parse(
        '[ROUTE]\u001fpop\u001fdialog\u001fSheet\u001f/a\u001f\u001f1700',
      );
      expect(step?.operation, 'pop');
      expect(step?.name, 'Sheet');
      expect(step?.timeMs, 1700);
      expect(RouteStep.parse('plain'), isNull);
    });
  });

  group('with password', () {
    test('logs in and sends the token', () async {
      await boot(serverPassword: 'pw', clientPassword: 'pw');
      addTearDown(shutdown);
      expect(await tools.listDevices({}), contains(addr));
      await tools.readSystem({'address': addr});
      expect(fake.lastSocketAuth, 'Bearer ${FakeServer.token}');
      expect(fake.requestLog, contains('POST /api/v1/auth/verify'));
    });

    test('missing password explains the flag', () async {
      await boot(serverPassword: 'pw');
      addTearDown(shutdown);
      await expectLater(
        tools.listDevices({}),
        throwsA(
          isA<LogspyException>().having(
            (e) => e.message,
            'message',
            contains('--password'),
          ),
        ),
      );
    });

    test('wrong password is rejected', () async {
      await boot(serverPassword: 'pw', clientPassword: 'nope');
      addTearDown(shutdown);
      await expectLater(
        tools.listDevices({}),
        throwsA(
          isA<LogspyException>().having(
            (e) => e.message,
            'message',
            contains('rejected'),
          ),
        ),
      );
    });

    test('password is harmless when the server has none', () async {
      await boot(clientPassword: 'pw');
      addTearDown(shutdown);
      expect(await tools.listDevices({}), contains(addr));
    });
  });

  test('idle sessions close', () async {
    await boot(idle: const Duration(milliseconds: 300));
    addTearDown(shutdown);
    await tools.readConsole({'address': addr});
    expect(sessions.openCount, 1);
    await Future<void>.delayed(const Duration(milliseconds: 900));
    expect(sessions.openCount, 0);
  });

  test('unreachable server is a readable error', () async {
    final dead = LogspyApi(server: 'localhost:1');
    final t = LogspyTools(dead, SessionManager(dead));
    addTearDown(() => t.sessions.dispose());
    await expectLater(
      t.listDevices({}),
      throwsA(
        isA<LogspyException>().having(
          (e) => e.message,
          'message',
          contains('Cannot reach'),
        ),
      ),
    );
  });

  test('MCP server lists tools and answers a call over a channel', () async {
    await boot();
    addTearDown(shutdown);
    final toServer = StreamController<List<int>>();
    final fromServer = StreamController<List<int>>();
    final server = LogspyMcpServer(
      stdioChannel(input: toServer.stream, output: fromServer.sink),
      tools,
    );
    addTearDown(server.shutdown);
    final replies = StreamIterator(
      fromServer.stream.transform(utf8.decoder).transform(const LineSplitter()),
    );
    void send(Map req) => toServer.add(utf8.encode('${jsonEncode(req)}\n'));
    Future<Map> ask(Map req) async {
      send(req);
      await replies.moveNext();
      return jsonDecode(replies.current) as Map;
    }

    final init = await ask({
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'initialize',
      'params': {
        'protocolVersion': ProtocolVersion.latestSupported.versionString,
        'capabilities': {},
        'clientInfo': {'name': 't', 'version': '1'},
      },
    });
    expect((init['result'] as Map)['serverInfo'], isNotNull);
    send({'jsonrpc': '2.0', 'method': 'notifications/initialized'});
    final list = await ask({'jsonrpc': '2.0', 'id': 2, 'method': 'tools/list'});
    final names = [
      for (final t in (list['result'] as Map)['tools'] as List)
        (t as Map)['name'],
    ];
    expect(names, [
      'list_devices',
      'read_console',
      'read_errors',
      'read_network',
      'get_request',
      'diff_requests',
      'read_routes',
      'read_system',
      'list_recordings',
      'get_recording',
      'device_status',
      'list_actions',
      'wait_for',
      'bug_report',
      'read_settings',
      'list_issues',
      'get_issue',
      'simulate_settings',
    ]);
    final call = await ask({
      'jsonrpc': '2.0',
      'id': 3,
      'method': 'tools/call',
      'params': {'name': 'list_devices', 'arguments': {}},
    });
    expect(jsonEncode(call['result']), contains(addr));
  });
}
