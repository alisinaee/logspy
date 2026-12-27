import 'dart:io';

import 'package:chopper/chopper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:logspy/logspy.dart';
import 'package:logspy/src/capture/network/io_capture.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy_chopper/logspy_chopper.dart';

class _FakeChain<T> implements Chain<T> {
  _FakeChain(this.request, this._response);

  @override
  final Request request;
  final Response<T> _response;

  @override
  Future<Response<T>> proceed(Request request) async => _response;
}

void main() {
  tearDown(LogSpyRuntime.reset);

  test('records Chopper request and response without altering them', () async {
    final runtime = LogSpyRuntime.forTest(
      const LogSpyConfig(enabled: true, server: 'localhost:1'),
      activate: true,
    );
    const interceptor = LogSpyChopperInterceptor();
    final req = Request('GET', Uri.parse('/users'), Uri.parse('https://api.example.com'));
    final expected = Response<String>(http.Response('{"ok":true}', 200), '{"ok":true}');

    final actual = await interceptor.intercept(_FakeChain(req, expected));
    expect(actual.statusCode, 200);
    final entry = runtime.store.requests.single;
    expect(entry.source, 'chopper');
    expect(entry.status, 200);
    expect(entry.url.toString(), 'https://api.example.com/users');
  });

  test('a real request has one row, not a second one from dart:io', () async {
    // flutter_test's overrides answer every request with status 400.
    final overrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = overrides);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.write('ok');
      await request.response.close();
    });
    final runtime = LogSpyRuntime.forTest(
      const LogSpyConfig(enabled: true, server: 'localhost:1'),
      activate: true,
    );
    installIoHttpCapture(runtime);
    addTearDown(uninstallIoHttpCapture);
    final base = Uri.parse('http://127.0.0.1:${server.port}');
    // Built after the hook, so its HttpClient is a captured one.
    final chopper = ChopperClient(
      baseUrl: base,
      interceptors: const [LogSpyChopperInterceptor()],
    );
    addTearDown(chopper.dispose);

    final response =
        await chopper.send<dynamic, dynamic>(Request('GET', Uri.parse('/users'), base));

    expect(response.statusCode, 200);
    final entry = runtime.store.requests.single;
    expect(entry.source, 'chopper');
    expect(entry.url.toString(), '$base/users');
  });
}
