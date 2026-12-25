// The server's privacy policy: it can only add to the app's own rules, and a
// server without one changes nothing.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/policy.dart';
import 'package:logspy/src/core/runtime.dart';

import '../transport/fake_channel.dart';
import 'remote_harness.dart';

const _own = LogSpyCapture(maxBodyBytes: 1000, urlLimits: {'/big': 5000, '/small': 10});

Map<String, Object?> _answer(Map<String, Object?> data) =>
    {'code': 'success', 'success': true, 'data': data};

const _strict = {
  'version': 3,
  'headers': ['x-foo'],
  'keys': ['iban'],
  'patterns': ['phone'],
  'maxBodyBytes': 500,
  'editable': true,
};

LogSpyPolicy _policy([Map<String, Object?> data = _strict]) => LogSpyPolicy.parse(_answer(data))!;

Future<void> _wait() => Future<void>.delayed(const Duration(milliseconds: 20));

/// A runtime whose server answers the policy with [policy].
({LogSpyRuntime runtime, List<http.BaseRequest> asked, FakeChannel Function() channel}) _server(
  Future<http.Response> Function() policy,
) {
  final asked = <http.BaseRequest>[];
  FakeChannel? channel;
  final runtime = LogSpyRuntime.forTest(
    remoteConfig,
    activate: true,
    httpClient: MockClient((request) async {
      asked.add(request);
      if (request.url.path == '/api/v1/privacy-policy') return policy();
      return http.Response('{"data":{"address":"room-1","name":"n"}}', 200);
    }),
    channelFactory: (_) => channel = FakeChannel(),
  );
  addTearDown(LogSpyRuntime.reset);
  return (runtime: runtime, asked: asked, channel: () => channel!);
}

String _tag(FakeChannel channel) =>
    (((channel.sentOf('updateRoomInfo').last['content']! as Map)['info']! as Map)['tags']!
        as Map)['privacy']! as String;

void main() {
  test('strictest wins: lists are joined and limits only go down', () {
    final merged = _policy().applyTo(_own);
    expect(merged.redactHeaders, containsAll({'authorization', 'x-foo'}));
    expect(merged.redactBodyKeys, containsAll({'password', 'iban'}));
    expect(merged.redactQueryParams, contains('iban'));
    expect(merged.redactPatterns, containsAll({LogSpyPattern.jwt, LogSpyPattern.phone}));
    expect(merged.maxBodyBytes, 500);
    expect(merged.urlLimits, {'/big': 500, '/small': 10});

    final loose = _policy({'version': 1, 'maxBodyBytes': 9000}).applyTo(_own);
    expect(loose.maxBodyBytes, 1000);
    expect(loose.redactBodyKeys, _own.redactBodyKeys);
  });

  test('what is not valid is ignored', () {
    final policy = _policy({
      'version': 2,
      'headers': ['ok-1', 'has space', '', 7, 'x' * 65],
      'keys': '*',
      'patterns': ['nope', 'card'],
      'maxBodyBytes': -1,
    });
    expect(policy.headers, {'ok-1'});
    expect(policy.keys, isEmpty);
    expect(policy.patterns, {LogSpyPattern.card});
    expect(policy.maxBodyBytes, isNull);
    for (final answer in <Object?>[
      null,
      '<html>',
      {'success': false, 'data': _strict},
      {'success': true, 'data': <String, Object?>{}},
    ]) {
      expect(LogSpyPolicy.parse(answer), isNull, reason: '$answer');
    }
  });

  test('a server without a policy, and a failure, change nothing', () async {
    for (final answer in [
      () async => http.Response('not found', 404),
      () async => http.Response('<!doctype html><p>the panel</p>', 200),
      () async => http.Response('{"success":true,"data":{"version":"x"}}', 200),
      () async => http.Response('x' * (LogSpyPolicy.maxAnswer + 1), 200),
      () async => throw const FormatException('offline'),
    ]) {
      final server = _server(answer);
      server.runtime.socket.start('device');
      await _wait();
      expect(server.runtime.capture.redactBodyKeys, const LogSpyCapture().redactBodyKeys);
      expect(_tag(server.channel()), '0');
      LogSpyRuntime.reset();
    }
  });

  test('fetched on connect, shown in the tag, and kept when a later fetch fails', () async {
    var fail = false;
    final server = _server(
      () async => fail ? http.Response('', 500) : http.Response(jsonEncode(_answer(_strict)), 200),
    );
    server.runtime.socket.start('device');
    await _wait();
    expect(_tag(server.channel()), '3');
    expect(server.asked.where((r) => r.url.path.endsWith('privacy-policy')), hasLength(1));
    // LOGSPY does not record its own request.
    expect(server.runtime.store.requests, isEmpty);
    fail = true;
    await server.runtime.refreshPolicy();
    expect(server.runtime.capture.redactBodyKeys, contains('iban'));
  });

  test('the rules hold for what was kept before they arrived', () async {
    final answer = Completer<http.Response>();
    final server = _server(() => answer.future);
    final runtime = server.runtime;
    final recorded = <String>[];
    runtime.socket.start('device');
    await _wait();
    // Nothing is sent before the rules are known.
    LogSpy.log('iban: IR1234 call +98 912 345 6789', data: {'iban': 'IR1234'});
    final call = runtime.network.start(
      method: 'POST',
      url: Uri.parse('https://api.test/?iban=IR1234'),
      source: 'x',
      headers: const [MapEntry('x-foo', 'IR1234')],
      body: '{"iban":"IR1234"}',
    )!;
    await _wait();
    answer.complete(http.Response(jsonEncode(_answer(_strict)), 200));
    await _wait();
    call.complete(body: '{"iban":"IR1234"}', status: 200);
    runtime.recorder.onItem = (_, __, json) => recorded.add(json);
    final channel = server.channel();
    channel.serverSend({
      'type': 'connect',
      'content': {
        'selfConnection': self,
        'roomConnections': [self],
      },
    });
    channel.serverSend({
      'type': 'message',
      'content': {
        'data': {'type': 'debugger-online', 'data': null},
        'from': panel,
        'to': self,
      },
    });
    await _wait();
    final sent = channel.rawSent.join();
    expect(sent, contains('api.test'));
    expect(sent, isNot(contains('IR1234')));
    expect(sent, isNot(contains('912 345')));
    expect(recorded.join(), isNot(contains('IR1234')));
  });
}
