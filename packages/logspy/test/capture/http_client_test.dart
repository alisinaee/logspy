@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/runtime.dart';

LogSpyConfig _config({LogSpyCapture capture = const LogSpyCapture()}) =>
    LogSpyConfig(enabled: true, server: 'srv:6752', capture: capture);

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  tearDown(LogSpyRuntime.reset);

  group('LogSpyHttpClient with LOGSPY on', () {
    late LogSpyRuntime runtime;

    setUp(() => runtime = LogSpyRuntime.forTest(_config(), activate: true));

    test('records one row with status and body, and the caller still gets the body', () async {
      final client = LogSpyHttpClient(MockClient((request) async {
        return http.Response(
          jsonEncode({'name': 'logspy'}),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }));
      final response = await client.get(Uri.parse('https://api.test/hello?a=1'));
      await _settle();

      expect(response.statusCode, 200);
      expect(response.body, '{"name":"logspy"}');
      expect(response.headers['content-type'], 'application/json');

      expect(runtime.store.requests, hasLength(1));
      final row = runtime.store.requests.single;
      expect(row.method, 'GET');
      expect(row.url.toString(), 'https://api.test/hello?a=1');
      expect(row.source, 'http');
      expect(row.status, 200);
      expect(row.statusText, 'OK');
      expect(row.readyState, 4);
      expect(row.responseBody, '{"name":"logspy"}');
      expect(row.contentType, 'application/json');
      expect(row.isFailed, isFalse);
    });

    test('a streamed response is delivered chunk by chunk and recorded after the last', () async {
      final client = LogSpyHttpClient(MockClient.streaming((request, _) async {
        return http.StreamedResponse(
          Stream.fromIterable([utf8.encode('one,'), utf8.encode('two,'), utf8.encode('three')]),
          200,
          headers: {'content-type': 'text/plain'},
        );
      }));
      final streamed = await client.send(http.Request('GET', Uri.parse('https://api.test/s')));
      expect(runtime.store.requests.single.readyState, 2);
      final chunks = await streamed.stream.toList();
      await _settle();
      expect(chunks, hasLength(3));
      expect(utf8.decode(chunks.expand((c) => c).toList()), 'one,two,three');
      final row = runtime.store.requests.single;
      expect(row.readyState, 4);
      expect(row.responseBody, 'one,two,three');
    });

    test('POST records the request body and redacts secrets', () async {
      late http.Request seen;
      final client = LogSpyHttpClient(MockClient((request) async {
        seen = request;
        return http.Response('created', 201);
      }));
      await client.post(
        Uri.parse('https://api.test/items'),
        headers: {'Authorization': 'Bearer top-secret', 'Content-Type': 'application/json'},
        body: '{"title":"x"}',
      );
      await _settle();
      // The server side saw the real header.
      expect(seen.headers['Authorization'], 'Bearer top-secret');
      final row = runtime.store.requests.single;
      expect(row.method, 'POST');
      expect(row.requestBody, '{"title":"x"}');
      expect({for (final h in row.requestHeaders) h.key: h.value}['Authorization'], '<redacted>');
      expect(row.status, 201);
      expect(row.statusText, 'Created');
      expect(jsonEncode(row.toWire()), isNot(contains('top-secret')));
    });

    test('a 404 is a failed row but the caller gets the response', () async {
      final client = LogSpyHttpClient(MockClient((_) async => http.Response('nope', 404)));
      final response = await client.get(Uri.parse('https://api.test/missing'));
      await _settle();
      expect(response.statusCode, 404);
      expect(response.body, 'nope');
      final row = runtime.store.requests.single;
      expect(row.status, 404);
      expect(row.isFailed, isTrue);
      expect(row.responseBody, 'nope');
    });

    test('an exception is recorded and rethrown unchanged', () async {
      final client =
          LogSpyHttpClient(MockClient((_) async => throw http.ClientException('no route')));
      await expectLater(
        client.get(Uri.parse('https://api.test/x')),
        throwsA(isA<http.ClientException>().having((e) => e.message, 'message', 'no route')),
      );
      final row = runtime.store.requests.single;
      expect(row.isDone, isTrue);
      expect(row.isFailed, isTrue);
      expect(row.status, 0);
      expect(row.statusText, 'Failed');
      expect(row.error, contains('no route'));
    });

    test('a stream error is recorded and passed on', () async {
      final client = LogSpyHttpClient(MockClient.streaming((request, _) async {
        return http.StreamedResponse(
          Stream<List<int>>.fromFutures([
            Future.value([1, 2]),
            Future<List<int>>.error(StateError('cut')),
          ]),
          200,
        );
      }));
      final streamed = await client.send(http.Request('GET', Uri.parse('https://api.test/e')));
      await expectLater(streamed.stream.drain<void>(), throwsStateError);
      expect(runtime.store.requests.single.error, contains('cut'));
    });

    test('a cancelled stream is done, with the part that was read', () async {
      // ignore: close_sinks
      final source = StreamController<List<int>>();
      final client = LogSpyHttpClient(
        MockClient.streaming((_, __) async => http.StreamedResponse(source.stream, 200)),
      );
      final response = await client.send(http.Request('GET', Uri.parse('https://api.test/chat')));
      final reading = response.stream.listen((_) {});
      source.add(utf8.encode('{"token":"SECRET","text":"Hel'));
      await _settle();
      await reading.cancel();
      expect(source.hasListener, isFalse);
      final row = runtime.store.requests.single;
      expect(row.isDone, isTrue);
      expect(row.isFailed, isFalse);
      // What follows the last delimiter may be half a secret, so it is left out.
      expect(row.responseBody, '{"token":"<redacted>","text":"');
      expect(row.responseReason, 'The app stopped reading the response');
    });

    test('part of an image is not kept', () async {
      // ignore: close_sinks
      final source = StreamController<List<int>>();
      final client = LogSpyHttpClient(
        MockClient.streaming((_, __) async =>
            http.StreamedResponse(source.stream, 200, headers: {'content-type': 'image/png'})),
      );
      final response = await client.send(http.Request('GET', Uri.parse('https://api.test/a.png')));
      final reading = response.stream.listen((_) {});
      source.add([1, 2, 3]);
      await _settle();
      await reading.cancel();
      expect(runtime.store.requests.single.responseBody, '');
      expect(runtime.store.requests.single.responseReason, isNotNull);
    });

    test('binary bytes reach the caller untouched and are noted as binary', () async {
      final bytes = List<int>.generate(256, (i) => i);
      final client = LogSpyHttpClient(MockClient((_) async => http.Response.bytes(
            bytes,
            200,
            headers: {'content-type': 'application/octet-stream'},
          )));
      final response = await client.get(Uri.parse('https://api.test/bin'));
      await _settle();
      expect(response.bodyBytes, bytes);
      expect(runtime.store.requests.single.responseBody, '(binary, 256 B)');
    });

    test('images are recorded as data urls', () async {
      final client = LogSpyHttpClient(MockClient((_) async => http.Response.bytes(
            [1, 2, 3],
            200,
            headers: {'content-type': 'image/png'},
          )));
      await client.get(Uri.parse('https://api.test/a.png'));
      await _settle();
      expect(runtime.store.requests.single.responseBody, 'data:image/png;base64,AQID');
    });

    test('a body over maxBodyBytes is not kept but is still delivered', () async {
      final r = LogSpyRuntime.forTest(_config(capture: const LogSpyCapture(maxBodyBytes: 10)),
          activate: true);
      final client = LogSpyHttpClient(MockClient((_) async => http.Response('x' * 100, 200)));
      final response = await client.get(Uri.parse('https://api.test/big'));
      await _settle();
      expect(response.body, 'x' * 100);
      final row = r.store.requests.single;
      expect(row.responseBody, '');
      expect(row.responseReason, 'Exceed maximum limit');
    });

    test('a request body over maxBodyBytes is noted with its size', () async {
      runtime = LogSpyRuntime.forTest(
        const LogSpyConfig(
          enabled: true,
          server: 'srv:6752',
          capture: LogSpyCapture(maxBodyBytes: 1024),
        ),
        activate: true,
      );
      late http.Request sent;
      final client = LogSpyHttpClient(MockClient((request) async {
        sent = request;
        return http.Response('ok', 200);
      }));
      await client.post(Uri.parse('https://api.test/import'), body: 'x' * 2048);
      expect(sent.body, hasLength(2048));
      expect(runtime.store.requests.single.requestBody, '(text, 2.0 KB, over the limit)');
    });

    test('multipart and streamed requests are described, not dumped', () async {
      final client = LogSpyHttpClient(MockClient((_) async => http.Response('ok', 200)));
      final multipart = http.MultipartRequest('POST', Uri.parse('https://api.test/up'))
        ..fields['name'] = 'a'
        ..files.add(http.MultipartFile.fromBytes('file', [1, 2, 3], filename: 'f.bin'));
      await client.send(multipart).then((r) => r.stream.drain<void>());
      final streamed = http.StreamedRequest('PUT', Uri.parse('https://api.test/s'))..sink.add([1]);
      unawaited(streamed.sink.close());
      await client.send(streamed).then((r) => r.stream.drain<void>());
      await _settle();
      expect(runtime.store.requests[0].requestBody, 'name=a\nfile=@f.bin (3 bytes)');
      expect(runtime.store.requests[0].requestHeaders.single.value, 'multipart/form-data');
      expect(runtime.store.requests[1].requestBody, '(stream)');
    });

    test('leaves no claim for a client that does not use dart:io', () async {
      final client = LogSpyHttpClient(MockClient((_) async => http.Response('ok', 200)));
      final url = Uri.parse('https://api.test/claimed');
      await client.get(url);
      expect(runtime.network.takeClaim('GET', url), isFalse);
    });

    test('ignored urls and the own server are forwarded but not recorded', () async {
      final r = LogSpyRuntime.forTest(
        _config(capture: const LogSpyCapture(ignoreUrls: ['/private'])),
        activate: true,
      );
      final client = LogSpyHttpClient(MockClient((_) async => http.Response('ok', 200)));
      expect((await client.get(Uri.parse('https://api.test/private/x'))).body, 'ok');
      expect((await client.get(Uri.parse('http://srv:6752/api/v1/room/list'))).body, 'ok');
      await _settle();
      expect(r.store.requests, isEmpty);
    });

    test('a paused runtime records nothing', () async {
      runtime.paused = true;
      final client = LogSpyHttpClient(MockClient((_) async => http.Response('ok', 200)));
      expect((await client.get(Uri.parse('https://api.test/p'))).body, 'ok');
      await _settle();
      expect(runtime.store.requests, isEmpty);
    });

    test('close closes the inner client', () {
      var closed = false;
      final inner = _CloseSpy(() => closed = true);
      LogSpyHttpClient(inner).close();
      expect(closed, isTrue);
    });
  });

  group('LogSpyHttpClient with LOGSPY off', () {
    test('just forwards', () async {
      expect(LogSpyRuntime.instance, isNull);
      final client = LogSpyHttpClient(MockClient((_) async => http.Response('plain', 200)));
      final response = await client.get(Uri.parse('https://api.test/off'));
      expect(response.body, 'plain');
    });

    test('exceptions still propagate', () async {
      final client = LogSpyHttpClient(MockClient((_) async => throw StateError('x')));
      await expectLater(client.get(Uri.parse('https://api.test/off')), throwsStateError);
    });
  });
}

class _CloseSpy extends http.BaseClient {
  _CloseSpy(this.onClose);
  final void Function() onClose;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => throw UnimplementedError();

  @override
  void close() => onClose();
}
