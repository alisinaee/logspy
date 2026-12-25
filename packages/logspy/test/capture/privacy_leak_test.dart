// One fake token and one fake password, sent in through every door. Neither may
// come out: not on the socket, in the viewer, in a recording or in the file of
// the last run.
// ignore_for_file: avoid_print
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/capture/errors.dart';
import 'package:logspy/src/capture/storage.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/format/curl.dart';
import 'package:logspy/src/format/har.dart';
import 'package:logspy/src/recording/last_run.dart';
import 'package:logspy/src/ui/export.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/remote_harness.dart';
import '../support/memory_store.dart';
import '../transport/fake_channel.dart';

const jwt = 'eyJhbGciOiJGQUtFIn0.eyJzdWIiOiJmYWtlLXVzZXIifQ.ZmFrZS1zaWduYXR1cmU';
const password = 'Fak3Pa55word';

class _Login {
  @override
  String toString() => 'Login(password: $password, token: $jwt)';
  Map<String, Object?> toJson() => {'password': password, 'note': jwt};
}

Future<void> _wait() => Future<void>.delayed(const Duration(milliseconds: 30));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('neither secret gets out', () async {
    SharedPreferences.setMockInitialValues({
      'password': password,
      'auth.token': jwt,
      'session': jwt,
      'profile': '{"password":"$password"}',
      'note': 'password=$password',
    });
    final remote = Remote();
    addTearDown(LogSpyRuntime.reset);
    final runtime = remote.runtime;
    final disk = MemoryStore();
    final keeper = runtime.lastRun = LastRunKeeper(runtime, disk);
    final recorded = <String>[];
    runtime.recorder.onItem = (type, time, json) {
      recorded.add(json);
      keeper.add(type, time, json);
    };
    await keeper.start();
    remote.connect();
    await _wait();
    remote.join();
    remote.send('debugger-online', null);
    runtime.startRecording();
    runtime.console.installDebugPrint();
    final errors = ErrorHooks.install(runtime);

    runZoned(() {
      print('print password=$password jwt $jwt');
      debugPrint('{"password":"$password","t":"$jwt"}');
    }, zoneSpecification: runtime.console.zoneSpecification);

    LogSpy.log('log $jwt',
        data: {
          'password': password,
          'list': [
            {'access_token': jwt, 'seen': 'Bearer $jwt'},
            {
              'deep': {'pin': password, 'at': jwt}
            },
          ],
          'login': _Login(),
          'many': {jwt},
          jwt: 'key',
        },
        tag: 'password=$password',
        stackTrace: StackTrace.fromString('#0 f token=$password $jwt'));
    // The name in one part and the value in the next.
    LogSpy.log('token:', data: password);
    LogSpy.log('password', data: 90210555);
    LogSpy.log('got accessToken =', data: {'value': password});
    LogSpy.log('auth.token:', data: [password]);
    LogSpy.log(_Login(), data: [password.length, 'password: $password']);
    runtime.recordZoneError(StateError('bad password=$password for $jwt'), StackTrace.current);
    errors.uninstall();

    final client = LogSpyHttpClient(MockClient((request) async => http.Response(
          jsonEncode({'password': password, 'jwt_in_text': 'see $jwt'}),
          200,
          headers: {'content-type': 'application/json', 'set-cookie': 'a=$password', 'x-t': jwt},
        )));
    final url = Uri.parse('https://bob:$password@api.test/u/$jwt?password=$password&q=$jwt');
    await client.post(url,
        headers: {
          'authorization': 'Bearer $jwt',
          'cookie': 'p=$password',
          'referer': '$url',
          'x-note': 'password=$password',
          'content-type': 'application/json',
        },
        body: jsonEncode({'password': password, 'extra': jwt}));
    runtime.network
        .start(method: 'GET', url: url, source: 'x')!
        .fail(StateError('no route to $url with password=$password'));

    final server = FakeChannel();
    final socket = LogSpyWebSocketChannel(server, url: url.replace(scheme: 'wss'));
    final reading = socket.stream.listen((_) {});
    socket.sink.add('{"password":"$password","token":"$jwt"}');
    server.serverSendRaw('hello $jwt password=$password');
    await _wait();
    await socket.sink.close(1000, 'bye password=$password $jwt');
    await reading.cancel();

    LogSpy.navigatorObserver.didPush(
      MaterialPageRoute<void>(
        builder: (_) => const SizedBox(),
        settings: RouteSettings(name: '/reset/$jwt?password=$password'),
      ),
      null,
    );
    LogSpy.identify(jwt, traits: {'t': jwt});
    runtime.actions.add('leak', () => 'password=$password $jwt');
    remote.command('/run leak');
    remote.command('/status');
    remote.send('refresh', 'AppStorage');
    remote.send('refresh', 'system');
    await _wait();
    final storage = await readStorage(redactKeys: runtime.capture.redactBodyKeys);

    // Open every expandable value, as a panel would.
    final asked = <String>{};
    for (var round = 0; round < 6; round++) {
      for (final match in RegExp(r'"__atomId":"([^"]+)"').allMatches('${server.rawSent}'
          '${remote.channel.rawSent.join()}')) {
        if (asked.add(match[1]!)) remote.send('atom-detail', match[1]);
      }
      await _wait();
    }
    expect(asked, isNotEmpty);

    await keeper.flush();
    final requests = runtime.store.requests;
    final everywhere = {
      'socket': remote.channel.rawSent.join(),
      'viewer console': runtime.store.logs.map((l) => '${l.text} ${l.tag} ${l.stackTrace}').join(),
      'viewer requests': requests.map((r) => jsonEncode(r.toWire())).join(),
      'curl': requests.map(buildCurl).join(),
      'har': buildHar(requests),
      'export': fullExport(runtime),
      'storage': jsonEncode(storage),
      'recording': recorded.join(),
      'last run': disk.slots.values.join(),
    };
    for (final MapEntry(:key, :value) in everywhere.entries) {
      expect(value, isNot(contains(password)), reason: key);
      expect(value, isNot(contains('eyJ')), reason: key);
      expect(value, isNot(contains('90210555')), reason: key);
    }
    for (final key in ['socket', 'recording', 'last run', 'export']) {
      expect(everywhere[key], contains('redacted'), reason: key);
    }
    // And everything did get there.
    for (final part in ['print ', 'log ', 'api.test', '/reset/', 'hello ', 'profile', 'no route']) {
      expect(everywhere['socket'], contains(part), reason: part);
    }
    runtime.console.uninstallDebugPrint();
    keeper.dispose();
  });
}
