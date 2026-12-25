@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/capture/network/io_capture.dart';
import 'package:logspy/src/core/config.dart';
import 'package:logspy/src/core/runtime.dart';

LogSpyConfig _config({LogSpyCapture capture = const LogSpyCapture()}) =>
    LogSpyConfig(enabled: true, server: 'srv:6752', capture: capture);

class _RecordedRequest {
  _RecordedRequest(this.method, this.path, this.headers, this.body);
  final String method;
  final String path;
  final HttpHeaders headers;
  final List<int> body;
}

/// A tiny local server that behaves like an API.
class _TestServer {
  _TestServer._(this.server);

  final HttpServer server;
  final List<_RecordedRequest> seen = [];

  static Future<_TestServer> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final s = _TestServer._(server);
    server.listen(s._handle);
    return s;
  }

  Uri url(String path) => Uri.parse('http://127.0.0.1:${server.port}$path');

  Future<void> _handle(HttpRequest request) async {
    final body = await request.fold<List<int>>([], (a, b) => a..addAll(b));
    seen.add(_RecordedRequest(request.method, request.uri.path, request.headers, body));
    final response = request.response;
    switch (request.uri.path) {
      case '/text':
        response.headers.contentType = ContentType.text;
        response.write('hello text');
      case '/json':
        response.headers.contentType = ContentType.json;
        response.add(body.isEmpty ? utf8.encode('{"empty":true}') : body);
      case '/binary':
        response.headers.contentType = ContentType.binary;
        response.add(List<int>.generate(300, (i) => i % 256));
      case '/stream':
        response.headers.contentType = ContentType.text;
        response.bufferOutput = false;
        for (final part in ['alpha;', 'beta;', 'gamma']) {
          response.write(part);
          await response.flush();
          await Future<void>.delayed(const Duration(milliseconds: 15));
        }
      case '/big':
        response.headers.contentType = ContentType.text;
        response.write('z' * 5000);
      case '/old':
        response.statusCode = HttpStatus.found;
        response.headers.set(HttpHeaders.locationHeader, '/text');
        response.write('moved');
      case '/empty':
        response.statusCode = HttpStatus.noContent;
      case '/socket':
        // ignore: close_sinks
        final socket = await WebSocketTransformer.upgrade(request);
        socket.listen(socket.add);
        return;
      default:
        response.statusCode = HttpStatus.notFound;
        response.headers.contentType = ContentType.text;
        response.write('nothing here');
    }
    await response.close();
  }

  Future<void> close() => server.close(force: true);
}

class _Result {
  _Result(this.status, this.bytes);
  final int status;
  final List<int> bytes;
  String get text => utf8.decode(bytes);
}

Future<_Result> _fetch(
  HttpClient client,
  String method,
  Uri url, {
  List<int>? body,
  Map<String, String> headers = const {},
  String? contentType,
}) async {
  final request = await client.openUrl(method, url);
  headers.forEach(request.headers.set);
  if (contentType != null) {
    request.headers.set(HttpHeaders.contentTypeHeader, contentType);
  }
  if (body != null) request.add(body);
  final response = await request.close();
  final bytes = await response.fold<List<int>>([], (a, b) => a..addAll(b));
  return _Result(response.statusCode, bytes);
}

Future<void> _settle() async {
  await Future<void>.delayed(const Duration(milliseconds: 20));
}

void main() {
  late LogSpyRuntime runtime;
  late _TestServer server;
  late HttpOverrides? originalOverrides;

  setUp(() async {
    originalOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    runtime = LogSpyRuntime.forTest(_config(), activate: true);
    server = await _TestServer.start();
  });

  tearDown(() async {
    uninstallIoHttpCapture();
    HttpOverrides.global = originalOverrides;
    await server.close();
    LogSpyRuntime.reset();
  });

  void install() => installIoHttpCapture(runtime);

  group('recording', () {
    test('GET text: one row, caller bytes unchanged', () async {
      install();
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final result = await _fetch(client, 'GET', server.url('/text?q=1'));
      await _settle();

      expect(result.status, 200);
      expect(result.text, 'hello text');
      expect(runtime.store.requests, hasLength(1));
      final row = runtime.store.requests.single;
      expect(row.method, 'GET');
      expect(row.url.path, '/text');
      expect(row.url.query, 'q=1');
      expect(row.source, 'io');
      expect(row.status, 200);
      expect(row.statusText, 'OK');
      expect(row.readyState, 4);
      expect(row.responseBody, 'hello text');
      expect(row.contentType, startsWith('text/plain'));
      expect(row.isFailed, isFalse);
      expect(row.duration, isNotNull);
    });

    group('while the connection is made', () {
      late Completer<void> reachable;
      late HttpClient client;

      setUp(() {
        install();
        reachable = Completer<void>();
        client = HttpClient()
          ..connectionFactory = (url, _, __) async {
            await reachable.future;
            return Socket.startConnect(url.host, url.port);
          };
      });
      tearDown(() => client.close(force: true));

      test('a request is listed, and gets its headers and body once they are sent', () async {
        final answer = _fetch(
          client,
          'POST',
          server.url('/json'),
          body: utf8.encode('{"a":1}'),
          headers: {'X-Plain': 'visible'},
        );
        final row = runtime.store.requests.single;
        expect(row.method, 'POST');
        expect(row.url, server.url('/json'));
        expect(row.isDone, isFalse);
        expect(row.requestHeaders, isEmpty);
        await _settle();
        expect(row.isDone, isFalse);

        reachable.complete();
        expect((await answer).text, '{"a":1}');
        await _settle();
        expect(runtime.store.requests, [same(row)]);
        expect(row.status, 200);
        expect(row.requestBody, '{"a":1}');
        expect({for (final h in row.requestHeaders) h.key: h.value},
            containsPair('x-plain', 'visible'));
        expect(row.duration, greaterThan(const Duration(milliseconds: 15)));
      });

      test('requests are listed in the order they were made', () async {
        final other = HttpClient();
        addTearDown(() => other.close(force: true));
        final slow = _fetch(client, 'GET', server.url('/text?n=1'));
        await _fetch(other, 'GET', server.url('/text?n=2'));
        reachable.complete();
        await slow;
        await _settle();
        expect([for (final r in runtime.store.requests) r.url.query], ['n=1', 'n=2']);
      });

      test('one that cannot be made is failed', () async {
        final answer = _fetch(client, 'GET', server.url('/text'));
        final row = runtime.store.requests.single;
        reachable.completeError(const SocketException('Failed host lookup'));
        await expectLater(answer, throwsA(isA<SocketException>()));
        expect(row.isFailed, isTrue);
        expect(row.error, contains('Failed host lookup'));
        expect(runtime.store.requests, hasLength(1));
      });

      test('nothing sent after a pause is kept', () async {
        final answer = _fetch(client, 'POST', server.url('/json'), body: utf8.encode('{"a":1}'));
        runtime.paused = true;
        reachable.complete();
        await answer;
        await _settle();
        final row = runtime.store.requests.single;
        expect(row.requestBody, isNull);
        expect(row.requestHeaders, isEmpty);
        expect(row.isDone, isTrue);
      });
    });

    test('a request the client refuses is failed, and the app gets the error', () async {
      install();
      final client = HttpClient()..close();
      expect(() => client.getUrl(server.url('/text')), throwsStateError);
      expect(runtime.store.requests.single.error, contains('closed'));
    });

    test('host, port and path give the address that dart:io uses', () async {
      install();
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final request = await client.get('127.0.0.1', server.server.port, '/text?q=1#top');
      final response = await request.close();
      await response.drain<void>();
      await _settle();
      expect(runtime.store.requests.single.url, request.uri);
    });

    test('POST json: request body and response both recorded', () async {
      install();
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      const payload = '{"name":"Zoë","n":[1,2,3]}';
      final result = await _fetch(
        client,
        'POST',
        server.url('/json'),
        body: utf8.encode(payload),
        contentType: 'application/json; charset=utf-8',
      );
      await _settle();
      expect(result.text, payload);
      expect(utf8.decode(server.seen.single.body), payload);
      final row = runtime.store.requests.single;
      expect(row.method, 'POST');
      expect(row.requestBody, payload);
      expect(row.responseBody, payload);
      expect(row.status, 200);
    });

    test('request.write and writeln are recorded as the body', () async {
      install();
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final request = await client.postUrl(server.url('/json'));
      request.headers.contentType = ContentType.json;
      request.write('{"a":');
      request.writeln('1}');
      final response = await request.close();
      await response.drain<void>();
      await _settle();
      expect(runtime.store.requests.single.requestBody, '{"a":1}\n');
      expect(utf8.decode(server.seen.single.body), '{"a":1}\n');
    });

    test('a streamed request body (addStream) is recorded and delivered', () async {
      install();
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final request = await client.postUrl(server.url('/json'));
      request.headers.contentType = ContentType.json;
      await request.addStream(Stream.fromIterable([utf8.encode('{"s":'), utf8.encode('2}')]));
      final response = await request.close();
      await response.drain<void>();
      await _settle();
      expect(utf8.decode(server.seen.single.body), '{"s":2}');
      expect(runtime.store.requests.single.requestBody, '{"s":2}');
    });

    test('404 is recorded as a failed row and the caller sees the body', () async {
      install();
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final result = await _fetch(client, 'GET', server.url('/nope'));
      await _settle();
      expect(result.status, 404);
      expect(result.text, 'nothing here');
      final row = runtime.store.requests.single;
      expect(row.status, 404);
      expect(row.statusText, 'Not Found');
      expect(row.isFailed, isTrue);
      expect(row.responseBody, 'nothing here');
    });

    test('a streamed response arrives in several chunks and is recorded whole', () async {
      install();
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final request = await client.getUrl(server.url('/stream'));
      final response = await request.close();
      final chunks = <List<int>>[];
      await for (final chunk in response) {
        chunks.add(chunk);
      }
      await _settle();
      expect(utf8.decode(chunks.expand((c) => c).toList()), 'alpha;beta;gamma');
      expect(chunks.length, greaterThan(1));
      final row = runtime.store.requests.single;
      expect(row.readyState, 4);
      expect(row.responseBody, 'alpha;beta;gamma');
    });

    test('binary responses are noted by size and reach the caller byte for byte', () async {
      install();
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final result = await _fetch(client, 'GET', server.url('/binary'));
      await _settle();
      expect(result.bytes, List<int>.generate(300, (i) => i % 256));
      expect(runtime.store.requests.single.responseBody, '(binary, 300 B)');
    });

    test('secret request headers are redacted in the row but sent for real', () async {
      install();
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      await _fetch(
        client,
        'GET',
        server.url('/text'),
        headers: {'Authorization': 'Bearer real-token', 'X-Plain': 'visible'},
      );
      await _settle();
      expect(server.seen.single.headers.value('authorization'), 'Bearer real-token');
      final row = runtime.store.requests.single;
      final values = {for (final h in row.requestHeaders) h.key.toLowerCase(): h.value};
      expect(values['authorization'], '<redacted>');
      expect(values['x-plain'], 'visible');
    });

    test('a response over maxBodyBytes is not kept but is delivered in full', () async {
      runtime = LogSpyRuntime.forTest(
        _config(capture: const LogSpyCapture(maxBodyBytes: 1000)),
        activate: true,
      );
      install();
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final result = await _fetch(client, 'GET', server.url('/big'));
      await _settle();
      expect(result.text, 'z' * 5000);
      final row = runtime.store.requests.single;
      expect(row.responseBody, '');
      expect(row.responseReason, 'Exceed maximum limit');
    });

    test('a request body over maxBodyBytes is described, not kept', () async {
      runtime = LogSpyRuntime.forTest(
        _config(capture: const LogSpyCapture(maxBodyBytes: 2048)),
        activate: true,
      );
      install();
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      await _fetch(client, 'POST', server.url('/json'),
          body: List.filled(4096, 65), contentType: 'text/plain');
      await _settle();
      expect(server.seen.single.body, hasLength(4096));
      expect(runtime.store.requests.single.requestBody,
          matches(r'^\(text, [\d.]+ KB, over the limit\)$'));
    });

    test('the convenience methods all go through the capture', () async {
      install();
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final url = server.url('/text');
      for (final open in <Future<HttpClientRequest> Function()>[
        () => client.getUrl(url),
        () => client.headUrl(url),
        () => client.deleteUrl(url),
        () => client.putUrl(url),
        () => client.patchUrl(url),
        () => client.get('127.0.0.1', server.server.port, '/text'),
        () => client.open('GET', '127.0.0.1', server.server.port, '/text'),
      ]) {
        final response = await (await open()).close();
        await response.drain<void>();
      }
      await _settle();
      expect([
        for (final r in runtime.store.requests) r.method
      ], [
        'GET',
        'HEAD',
        'DELETE',
        'PUT',
        'PATCH',
        'GET',
        'GET',
      ]);
    });
  });

  group('failures', () {
    test('connection refused reaches the caller unchanged', () async {
      final closed = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final port = closed.port;
      await closed.close(force: true);
      install();
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      await expectLater(
        _fetch(client, 'GET', Uri.parse('http://127.0.0.1:$port/x')),
        throwsA(isA<SocketException>()),
      );
    });

    test(
      'connection refused is recorded as a failed row',
      () async {
        final closed = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final port = closed.port;
        await closed.close(force: true);
        install();
        final client = HttpClient();
        addTearDown(() => client.close(force: true));
        await _fetch(client, 'GET', Uri.parse('http://127.0.0.1:$port/x'))
            .catchError((Object _) => _Result(0, []));
        await _settle();
        expect(runtime.store.requests, hasLength(1));
        expect(runtime.store.requests.single.isFailed, isTrue);
        expect(runtime.store.requests.single.error, contains('Connection refused'));
      },
    );

    test('the server closing mid-response fails the row', () async {
      final raw = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(raw.close);
      raw.listen((socket) async {
        await socket.first;
        socket.write(
            'HTTP/1.1 200 OK\r\ncontent-length: 100\r\ncontent-type: text/plain\r\n\r\nshort');
        await socket.flush();
        await socket.close();
      });
      install();
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      await expectLater(
        _fetch(client, 'GET', Uri.parse('http://127.0.0.1:${raw.port}/cut')),
        throwsA(isA<HttpException>()),
      );
      await _settle();
      final row = runtime.store.requests.single;
      expect(row.isDone, isTrue);
      expect(row.isFailed, isTrue);
      expect(row.error, isNotNull);
    });
  });

  group('time', () {
    const slow = Duration(milliseconds: 150);

    HttpClient slowClient(Future<ConnectionTask<Socket>> Function(Uri url) connect) {
      install();
      final client = HttpClient()
        ..connectionFactory = (url, proxyHost, proxyPort) async {
          await Future<void>.delayed(slow);
          return connect(url);
        };
      addTearDown(() => client.close(force: true));
      return client;
    }

    test('counts the time it took to connect', () async {
      final client = slowClient((url) => Socket.startConnect(url.host, url.port));
      final before = DateTime.now();
      await _fetch(client, 'GET', server.url('/text'));
      final row = runtime.store.requests.single;
      expect(row.duration, greaterThanOrEqualTo(slow));
      expect(row.startTime.difference(before), lessThan(slow));
    });

    test('counts the time until a connection failed', () async {
      final client = slowClient((_) => throw const SocketException('no route'));
      final before = DateTime.now();
      await expectLater(client.getUrl(server.url('/text')), throwsA(isA<SocketException>()));
      final row = runtime.store.requests.single;
      expect(row.error, contains('no route'));
      expect(row.duration, greaterThanOrEqualTo(slow));
      expect(row.startTime.difference(before), lessThan(slow));
    });
  });

  // Every one of these used to stay pending for good, and was missing from
  // recordings.
  group('a response that is not read to the end', () {
    late HttpClient client;

    setUp(() {
      install();
      client = HttpClient();
      addTearDown(() => client.close(force: true));
    });

    Future<HttpClientResponse> open(String path, {String method = 'GET'}) async {
      final request = await client.openUrl(method, server.url(path));
      request.followRedirects = false;
      return request.close();
    }

    test('cancelled: done, with the part that was read', () async {
      final response = await open('/stream');
      final got = <String>[];
      late final StreamSubscription<List<int>> reading;
      reading = response.listen((chunk) {
        got.add(utf8.decode(chunk));
        unawaited(reading.cancel());
      });
      await _settle();
      final row = runtime.store.requests.single;
      expect(got, ['alpha;']);
      expect(row.isDone, isTrue);
      expect(row.status, 200);
      expect(row.isFailed, isFalse);
      expect(row.responseBody, 'alpha;');
      expect(row.responseReason, 'The app stopped reading the response');
      expect(runtime.recorder.length, 1);
    });

    test('first, take and an early break count as cancelled', () async {
      expect(utf8.decode(await (await open('/stream')).first), 'alpha;');
      await (await open('/stream')).take(1).drain<void>();
      await for (final _ in await open('/stream')) {
        break;
      }
      await _settle();
      expect(runtime.store.requests, hasLength(3));
      expect(runtime.store.requests.every((r) => r.isDone), isTrue);
    });

    test('a redirect the app follows itself', () async {
      final response = await open('/old');
      final next = await response.redirect();
      expect(await utf8.decodeStream(next), 'hello text');
      final row = runtime.store.requests.single;
      expect(row.isDone, isTrue);
      expect(row.status, 302);
    });

    test('a WebSocket', () async {
      final socket = await WebSocket.connect(
        'ws://127.0.0.1:${server.server.port}/socket',
        customClient: client,
      );
      socket.add('hi');
      expect(await socket.first, 'hi');
      await socket.close();
      final row = runtime.store.requests.single;
      expect(row.isDone, isTrue);
      expect(row.status, 101);
      expect(row.isFailed, isFalse);
    });

    test('nothing to read: done as soon as the status is known', () async {
      expect((await open('/text', method: 'HEAD')).statusCode, 200);
      expect((await open('/empty')).statusCode, 204);
      expect(runtime.store.requests.map((r) => r.isDone), [true, true]);
    });

    test('pausing and resuming still holds the data back', () async {
      final response = await open('/stream');
      final got = StringBuffer();
      final ended = Completer<void>();
      // ignore: cancel_subscriptions
      final reading = response.transform(utf8.decoder).listen(got.write, onDone: ended.complete);
      reading.pause();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(got.toString(), isEmpty);
      expect(runtime.store.requests.single.isDone, isFalse);
      reading.resume();
      await ended.future;
      expect(got.toString(), 'alpha;beta;gamma');
      expect(runtime.store.requests.single.responseReason, isNull);
    });
  });

  group('what is not recorded', () {
    test('requests a higher level client already claimed', () async {
      install();
      final url = server.url('/text');
      runtime.network.claim('GET', url);
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      await _fetch(client, 'GET', url);
      await _settle();
      expect(runtime.store.requests, isEmpty);
      // The claim is used up; the next request is recorded.
      await _fetch(client, 'GET', url);
      await _settle();
      expect(runtime.store.requests, hasLength(1));
    });

    test('ignored urls', () async {
      runtime = LogSpyRuntime.forTest(
        _config(capture: const LogSpyCapture(ignoreUrls: ['/text'])),
        activate: true,
      );
      install();
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final result = await _fetch(client, 'GET', server.url('/text'));
      await _settle();
      expect(result.text, 'hello text');
      expect(runtime.store.requests, isEmpty);
    });

    test('LOGSPY\'s own server', () async {
      runtime = LogSpyRuntime.forTest(
        LogSpyConfig(enabled: true, server: '127.0.0.1:${server.server.port}'),
        activate: true,
      );
      install();
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      await _fetch(client, 'GET', server.url('/text'));
      await _settle();
      expect(runtime.store.requests, isEmpty);
    });

    test('while paused', () async {
      install();
      runtime.paused = true;
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      final result = await _fetch(client, 'GET', server.url('/text'));
      await _settle();
      expect(result.text, 'hello text');
      expect(runtime.store.requests, isEmpty);
    });

    test('everything when network capture is off', () async {
      runtime = LogSpyRuntime.forTest(
        _config(capture: const LogSpyCapture(network: false)),
        activate: true,
      );
      install();
      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      await _fetch(client, 'GET', server.url('/text'));
      await _settle();
      expect(runtime.store.requests, isEmpty);
    });
  });

  group('overrides', () {
    test('install sets HttpOverrides.global and uninstall restores null', () {
      expect(HttpOverrides.current, isNull);
      install();
      expect(HttpOverrides.current, isNotNull);
      uninstallIoHttpCapture();
      expect(HttpOverrides.current, isNull);
    });

    test('a previous HttpOverrides is still asked for the client and the proxy', () async {
      final previous = _CountingOverrides();
      HttpOverrides.global = previous;
      install();
      expect(identical(HttpOverrides.current, previous), isFalse);

      final client = HttpClient();
      addTearDown(() => client.close(force: true));
      expect(previous.createCalls, 1);

      final result = await _fetch(client, 'GET', server.url('/text'));
      expect(result.text, 'hello text');
      expect(runtime.store.requests, hasLength(1));
      expect(previous.proxyCalls, greaterThan(0));
      expect(previous.proxyUrls.single.path, '/text');

      uninstallIoHttpCapture();
      expect(identical(HttpOverrides.current, previous), isTrue);
    });

    test('uninstall does not clobber an override installed after LOGSPY', () {
      install();
      final later = _CountingOverrides();
      HttpOverrides.global = later;
      uninstallIoHttpCapture();
      expect(identical(HttpOverrides.current, later), isTrue);
    });

    test('uninstall without install is harmless', () {
      expect(uninstallIoHttpCapture, returnsNormally);
      expect(HttpOverrides.current, isNull);
    });

    test('the wrapped client forwards its settings', () {
      install();
      final client = HttpClient()
        ..autoUncompress = false
        ..idleTimeout = const Duration(seconds: 3)
        ..connectionTimeout = const Duration(seconds: 4)
        ..userAgent = 'logspy-test'
        ..maxConnectionsPerHost = 2;
      addTearDown(() => client.close(force: true));
      expect(client.autoUncompress, isFalse);
      expect(client.idleTimeout, const Duration(seconds: 3));
      expect(client.connectionTimeout, const Duration(seconds: 4));
      expect(client.userAgent, 'logspy-test');
      expect(client.maxConnectionsPerHost, 2);
    });
  });
}

class _CountingOverrides extends HttpOverrides {
  int createCalls = 0;
  int proxyCalls = 0;
  final List<Uri> proxyUrls = [];

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    createCalls++;
    return super.createHttpClient(context);
  }

  @override
  String findProxyFromEnvironment(Uri url, Map<String, String>? environment) {
    proxyCalls++;
    proxyUrls.add(url);
    return 'DIRECT';
  }
}
