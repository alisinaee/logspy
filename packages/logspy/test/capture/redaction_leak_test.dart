// No secret reaches the wire, a recording, cURL, HAR or the on-device text.
@TestOn('vm')
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:logspy/src/capture/network/http_client.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/format/curl.dart';
import 'package:logspy/src/format/har.dart';
import 'package:logspy/src/transport/socket.dart';

import '../support/fake_server.dart';

void main() {
  late FakeServer server;

  setUp(() async => server = await FakeServer.start());
  tearDown(() async {
    LogSpyRuntime.reset();
    await server.close();
  });

  test('requests, responses, URLs, headers and errors are redacted everywhere', () async {
    final logspy = await FakeServer.start();
    addTearDown(logspy.close);
    final runtime = LogSpyRuntime.forTest(
      LogSpyConfig(enabled: true, server: logspy.address),
      activate: true,
    );
    runtime.socket.start('test/1 logspy/1');
    await until(() => runtime.socket.state.value == LogSpyConnection.online);

    final client = LogSpyHttpClient();
    final url = 'http://${server.address}/login?access_token=SECRET-query&page=1';
    final sent = await client.post(
      Uri.parse(url),
      headers: {'content-type': 'application/json', 'referer': url},
      body: jsonEncode({'user': 'ali', 'password': 'SECRET-json'}),
    );
    // The app gets what the server sent.
    expect(sent.body, contains('SECRET-response'));
    expect(sent.request!.url.toString(), url);
    await client.post(Uri.parse(url), body: {'client_secret': 'SECRET-form'});
    final multipart = http.MultipartRequest('POST', Uri.parse(url))
      ..fields['pwd'] = 'SECRET-multi\nSECRET-line'
      ..fields['client_secret'] = 'SECRET-key\nSECRET-last==\nSECRET-end'
      ..fields['payload'] = '{"user":"ali","password":"SECRET-nested"}'
      ..fields['text'] = 'hi\ntoken=SECRET-inside';
    await (await client.send(multipart)).stream.drain<void>();
    final call = runtime.network.start(method: 'GET', url: Uri.parse(url), source: 'x')!;
    call.fail(StateError('no route to $url'));

    await until(() => logspy.frames.any((f) => f.contains('no route')));
    await runtime.recorder.upload(title: 't', note: 'n');

    final entries = runtime.store.requests;
    expect(entries, hasLength(4));
    final everywhere = {
      'wire': logspy.frames.join(),
      'recording': logspy.uploadedItems(0),
      'curl': entries.map(buildCurl).join(),
      'text': entries.map(describeRequest).join(),
      'har': buildHar(entries),
      'entries': entries.map((e) => '${e.url} ${e.error} ${jsonEncode(e.toWire())}').join(),
    };
    for (final MapEntry(:key, :value) in everywhere.entries) {
      expect(value, isNot(contains('SECRET')), reason: key);
      expect(value, contains('redacted'), reason: key);
    }
    expect(entries.first.responseBody, contains('"ok":true'));
  });
}
