// Long bodies: the app gets all of them, LOGSPY keeps the start and says so.
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/capture/network/body_limit.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/format/curl.dart';
import 'package:logspy/src/format/har.dart';
import 'package:logspy/src/model/websocket_entry.dart';

import '../transport/fake_channel.dart';
import '../ui/ui_harness.dart';

LogSpyRuntime _runtime(LogSpyCapture capture) {
  final runtime = LogSpyRuntime.forTest(
    LogSpyConfig(enabled: true, server: 'srv:1', capture: capture),
    activate: true,
  );
  addTearDown(LogSpyRuntime.reset);
  return runtime;
}

const _small = LogSpyCapture(maxBodyBytes: 100, bodyPreviewBytes: 40);
final _long = 'word ' * 60;
final _url = Uri.parse('https://api.test/one');

void main() {
  test('a streamed response over the limit: all for the app, the start for LOGSPY', () async {
    final runtime = _runtime(_small);
    final client = LogSpyHttpClient(MockClient.streaming((_, __) async => http.StreamedResponse(
          Stream.fromIterable([for (var i = 0; i < 30; i++) utf8.encode('word word ')]),
          200,
        )));
    final response = await client.send(http.Request('GET', _url));
    expect(await response.stream.bytesToString(), _long);
    final row = runtime.store.requests.single;
    expect(row.responseBody, 'word ' * 8);
    expect(row.toWire()['responseTruncated'], {'kept': 40, 'total': 300});
    expect(row.responseReason, 'First 40 B of 300 B');
    expect(row.toWire().containsKey('requestTruncated'), isFalse);
    expect(buildHar([row]), contains('First 40 B of 300 B'));
  });

  test('a cut request body is not sent by cURL as if it were whole', () {
    final runtime = _runtime(_small);
    final call = runtime.network.start(method: 'POST', url: _url, source: 'x', body: _long)!;
    expect(call.entry.toWire()['requestTruncated'], {'kept': 40, 'total': 300});
    expect(buildCurl(call.entry), contains('# body incomplete'));
    expect(buildCurl(call.entry), isNot(contains('--data-raw')));
    expect(buildHar([call.entry]), contains('Body incomplete: First 40 B of 300 B'));
  });

  test('a big map is not built up in memory to be cut', () {
    final runtime = _runtime(_small);
    final map = {'password': 'hunter2', 'list': List.filled(100000, 'word word')};
    final call = runtime.network.start(method: 'POST', url: _url, source: 'x', body: map)!;
    expect(call.entry.requestBody, startsWith('{"password":"<redacted>"'));
    expect(call.entry.requestTruncated!.total, greaterThan(1000000));
    expect(encodeJson(map, 100).bytes, hasLength(100));
  });

  test('half a secret at the cut is dropped, and no surrogate pair is split', () {
    final runtime = _runtime(const LogSpyCapture(maxBodyBytes: 30));
    final call = runtime.network.start(
      method: 'POST',
      url: _url,
      source: 'x',
      body: 'start of it, eyJhbGciOiJGQUtFIn0.eyJzdWIiOiJmYWtlIn0.sig',
    )!;
    expect(call.entry.requestBody, 'start of it, ');
    expect(utf8Prefix('ab😀', 5), 'ab');
    expect(wholeUtf8(utf8.encode('é').sublist(0, 1)), isEmpty);
  });

  test('a cut inside one very long string keeps the start of it', () {
    final runtime = _runtime(const LogSpyCapture(maxBodyBytes: 20000, bodyPreviewBytes: 8000));
    final body = '{"items":[{"id":0,"name":"item-0","blob":"${'x' * 30000}"}]}';
    final call = runtime.network.start(method: 'POST', url: _url, source: 'x', body: body)!;
    final kept = call.entry.requestBody!;
    expect(kept.length, greaterThan(7000), reason: 'was ${kept.length}');
    expect(kept, startsWith('{"items":[{"id":0,"name":"item-0","blob":"xxxx'));
    // A short half token at the cut still goes.
    final jwt = runtime.network.start(
      method: 'POST',
      url: _url,
      source: 'x',
      body: '{"note":"hello ${'a' * 20000} eyJhbGciOiJGQUtFIn0.eyJzdWIiOiJmYWtlIn0.sig"}',
    )!;
    expect(jwt.entry.requestBody, isNot(contains('eyJ')));
  });

  test('a limit of its own for a URL, and 0 keeps no body', () async {
    final runtime = _runtime(const LogSpyCapture(urlLimits: {'/secret': 0, '/one': 8}));
    final client = LogSpyHttpClient(MockClient((_) async => http.Response('abc def ghi', 200)));
    await client.post(Uri.parse('https://api.test/secret'), body: 'x');
    await client.get(_url);
    final [hidden, cut] = runtime.store.requests.toList();
    expect(hidden.requestBody, '(text, 1 B, over the limit)');
    expect(hidden.responseBody, '');
    expect(hidden.responseReason, 'Exceed maximum limit');
    expect(cut.responseBody, 'abc def ');
  });

  test('a WebSocket message over the limit keeps its start', () {
    final runtime = _runtime(_small);
    LogSpyWebSocketChannel(FakeChannel(), url: Uri.parse('wss://api.test/live')).sink.add(_long);
    final socket = runtime.store.requests.single as LogSpyWebSocketEntry;
    expect(socket.messages.single.data, '${'word ' * 8}… (cut)');
  });

  testWidgets('the viewer says how much of a body it has', (tester) async {
    screen(tester, const Size(900, 3000));
    final runtime = uiRuntime();
    final call = runtime.network.start(method: 'POST', url: _url, source: 'dio')!;
    call.entry
      ..requestBody = 'abc'
      ..requestTruncated = const LogSpyCut(3, 9000)
      ..responseBody = 'def'
      ..responseTruncated = const LogSpyCut(204800, null)
      ..readyState = 4
      ..status = 200;
    await tester.pumpWidget(overlayApp(runtime));
    await openViewer(tester, runtime);
    await tester.tap(find.text('Network'));
    await settle(tester);
    await tester.tap(find.text('/one'));
    await settle(tester);
    expect(find.text('First 3 B of 8.8 KB'), findsOneWidget);
    expect(find.text('First 200 KB'), findsOneWidget);
    await finish(tester);
  });
}
