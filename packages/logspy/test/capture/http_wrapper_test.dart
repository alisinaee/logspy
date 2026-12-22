@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:http/testing.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/runtime.dart';

class _UrlResponse extends http.StreamedResponse implements http.BaseResponseWithUrl {
  _UrlResponse(this.url) : super(const Stream.empty(), 200);

  @override
  final Uri url;
}

/// A wrapper such as a retry or auth client: not an [IOClient] itself.
class _Delegating extends http.BaseClient {
  _Delegating(this.inner);

  final http.Client inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    await Future<void>.delayed(Duration.zero);
    return inner.send(request);
  }
}

class _Fixed extends http.BaseClient {
  _Fixed(this.response);

  final http.StreamedResponse response;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async => response;
}

void main() {
  // flutter_test replaces HttpClient with a stub; these tests need the real one.
  HttpOverrides? testOverrides;
  late HttpServer server;
  late Uri base;

  setUp(() async {
    testOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = Uri.parse('http://127.0.0.1:${server.port}');
    server.listen((request) async {
      if (request.uri.path == '/moved') {
        await request.response.redirect(base.resolve('/final'));
        return;
      }
      request.response.write('ok');
      await request.response.close();
    });
  });

  tearDown(() async {
    LogSpyRuntime.reset();
    HttpOverrides.global = testOverrides;
    await server.close(force: true);
  });

  LogSpyRuntime on() => LogSpyRuntime.ensure(
        const LogSpyConfig(enabled: true, server: 'srv:1'),
      )!;

  group('claims', () {
    test('a client that never reaches dart:io leaves no claim behind', () async {
      final runtime = on();
      final url = base.resolve('/a');
      await LogSpyHttpClient(MockClient((_) async => http.Response('mock', 200))).get(url);
      final io = HttpClient();
      await (await (await io.getUrl(url)).close()).drain<void>();
      io.close(force: true);
      expect([for (final r in runtime.store.requests) r.source], ['http', 'io']);
    });

    test('a request through IOClient is recorded once', () async {
      final runtime = on();
      final client = LogSpyHttpClient(IOClient());
      await client.get(base.resolve('/b'));
      client.close();
      expect([for (final r in runtime.store.requests) r.source], ['http']);
    });

    test('a request through a wrapper around IOClient is recorded once', () async {
      final runtime = on();
      final client = LogSpyHttpClient(_Delegating(IOClient()));
      await client.get(base.resolve('/c'));
      client.close();
      expect([for (final r in runtime.store.requests) r.source], ['http']);
    });

    test('expired claims are purged and the number is capped', () {
      final recorder = on().network;
      var now = DateTime(2024);
      recorder.now = () => now;
      recorder.claim('GET', base.resolve('/old'));
      now = now.add(const Duration(seconds: 61));
      recorder.claim('GET', base.resolve('/new'));
      expect(recorder.claimCount, 1);
      for (var i = 0; i < 1000; i++) {
        recorder.claim('GET', base.resolve('/$i'));
      }
      expect(recorder.claimCount, lessThanOrEqualTo(200));
      expect(recorder.takeClaim('GET', base.resolve('/999')), isTrue);
    });
  });

  group('wrapped response', () {
    test('keeps the url of a response that has one', () async {
      on();
      final url = Uri.parse('https://api.test/final');
      final response = await LogSpyHttpClient(_Fixed(_UrlResponse(url)))
          .send(http.Request('GET', Uri.parse('https://api.test/first')));
      expect(response, isA<http.BaseResponseWithUrl>());
      expect((response as http.BaseResponseWithUrl).url, url);
    });

    test('adds no url to a response without one', () async {
      on();
      final response = await LogSpyHttpClient(
        _Fixed(http.StreamedResponse(const Stream.empty(), 200)),
      ).send(http.Request('GET', Uri.parse('https://api.test/x')));
      expect(response, isNot(isA<http.BaseResponseWithUrl>()));
    });

    test('keeps the url after a redirect and can detach the socket', () async {
      on();
      final client = LogSpyHttpClient(IOClient());
      final response = await client.send(http.Request('GET', base.resolve('/moved')));
      expect((response as http.BaseResponseWithUrl).url, base.resolve('/final'));
      expect(response, isA<IOStreamedResponse>());
      final socket = await (response as IOStreamedResponse).detachSocket();
      socket.destroy();
      client.close();
    });
  });
}
